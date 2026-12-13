import SwiftUI
import WebKit
import RackCore

/// A built-in browser for finding gear on retailer and manufacturer sites.
/// You browse normally; "Scan Page" reads the product you're looking at
/// (name, brand, price, specs, photos) and turns it into a library item.
@Observable
@MainActor
final class WebImportModel {
    let webView: WKWebView
    var address = ""
    var searchText = ""
    var site: SearchSite = .bh
    var isLoading = false
    var canGoBack = false
    var canGoForward = false

    var suggestion: ImportSuggestion? = nil
    var frontURL: String? = nil
    var rearURL: String? = nil
    /// Full / half / third rack — detected on scan, changeable before import.
    var width: RackWidth = .full
    var rackUnits: Int = 1
    var status: String? = nil
    var working = false
    var editor: GearEditorContext? = nil

    @ObservationIgnored private let delegate: BrowserDelegate

    init() {
        delegate = BrowserDelegate()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = ImageTools.browserUserAgent
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.navigationDelegate = delegate
        webView.uiDelegate = delegate
        delegate.onChange = { [weak self] in self?.sync() }
    }

    func sync() {
        address = webView.url?.absoluteString ?? address
        isLoading = webView.isLoading
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    func search() {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let url = site.searchURL(for: q) else { return }
        load(url)
    }

    func go() {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return }
        if raw.contains(" ") || !raw.contains(".") {
            searchText = raw
            search()
            return
        }
        let withScheme = raw.hasPrefix("http://") || raw.hasPrefix("https://") ? raw : "https://" + raw
        if let url = URL(string: withScheme) { load(url) }
    }

    func load(_ url: URL) {
        suggestion = nil
        status = nil
        webView.load(URLRequest(url: url))
    }

    // MARK: Scanning

    func scan() {
        status = "Reading this page…"
        webView.evaluateJavaScript(Self.scanScript) { [weak self] result, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let json = result as? String, let data = json.data(using: .utf8),
                      let page = try? JSONDecoder().decode(PageScrape.self, from: data) else {
                    self.status = "Couldn't read this page. \(error?.localizedDescription ?? "")"
                    return
                }
                let s = ProductPageParser.suggest(from: page)
                self.suggestion = s
                self.frontURL = s.images.first?.url
                self.rearURL = nil
                self.width = s.width
                self.rackUnits = s.rackUnits ?? 1
                self.status = s.images.isEmpty
                    ? "No product photos found. Try the product's own page, or drag a photo into the gear editor."
                    : "Found \(s.images.count) images. Click one for the front panel, ⌥-click for the rear."
            }
        }
    }

    /// Downloads the chosen photos and opens the gear editor pre-filled.
    func createGear() async {
        guard let s = suggestion else { return }
        working = true
        defer { working = false }
        status = "Downloading images…"
        var gear = s.makeGear()
        gear.width = width
        gear.rackUnits = rackUnits
        let referer = URL(string: s.pageURL)
        if let front = frontURL, let c = s.images.first(where: { $0.url == front }) {
            gear.frontImage = await fetch(c, referer: referer)
        }
        if let rear = rearURL, let c = s.images.first(where: { $0.url == rear }) {
            gear.rearImage = await fetch(c, referer: referer)
        }
        if let data = gear.frontImage, let trimmed = ImageTools.autoTrim(data) {
            gear.frontImage = trimmed
        }
        if let data = gear.rearImage, let trimmed = ImageTools.autoTrim(data) {
            gear.rearImage = trimmed
        }
        status = (frontURL != nil && gear.frontImage == nil)
            ? "The site wouldn't serve that image directly — drag it from the page into the editor instead."
            : "Review the details. If a photo is at an angle, click Straighten… under it. Then add it to your library."
        editor = GearEditorContext(gear: gear, target: .library, isNew: true)
    }

    /// Tries a direct download first, then fetches from inside the page
    /// (same cookies/session as the browser view), for each URL variant.
    private func fetch(_ c: ImageCandidate, referer: URL?) async -> Data? {
        for urlString in [c.url, c.fallbackURL].compactMap({ $0 }) {
            if let u = URL(string: urlString), let d = await ImageTools.download(u, referer: referer) { return d }
            if let d = await fetchViaPage(urlString) { return d }
        }
        return nil
    }

    private func fetchViaPage(_ urlString: String) async -> Data? {
        await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            webView.callAsyncJavaScript(Self.fetchScript, arguments: ["url": urlString], in: nil, in: .page) { result in
                var out: Data? = nil
                if case .success(let value) = result, let s = value as? String,
                   let comma = s.firstIndex(of: ",") {
                    out = Data(base64Encoded: String(s[s.index(after: comma)...]))
                }
                cont.resume(returning: out.flatMap { ImageTools.normalize($0) })
            }
        }
    }

    static let fetchScript = #"""
    try {
      const r = await fetch(url, { credentials: 'include' });
      if (!r.ok) return null;
      const blob = await r.blob();
      if (!blob.type.startsWith('image/')) return null;
      return await new Promise(resolve => {
        const fr = new FileReader();
        fr.onload = () => resolve(fr.result);
        fr.onerror = () => resolve(null);
        fr.readAsDataURL(blob);
      });
    } catch (e) { return null; }
    """#

    /// Collects metadata, structured product data (JSON-LD), visible text and
    /// sizeable images from the current page.
    static let scanScript = #"""
    (() => {
      const meta = {};
      document.querySelectorAll('meta').forEach(m => {
        const k = (m.getAttribute('property') || m.getAttribute('name') || m.getAttribute('itemprop') || '').toLowerCase();
        const v = m.getAttribute('content');
        if (k && v && !(k in meta)) meta[k] = v;
      });
      const images = [];
      const seen = new Set();
      const add = (src, w, h, alt) => {
        if (!src || seen.has(src) || src.startsWith('data:')) return;
        seen.add(src);
        images.push({ src: src, width: w || 0, height: h || 0, alt: alt || '' });
      };
      document.querySelectorAll('img').forEach(i => {
        const src = i.currentSrc || i.src;
        if (i.naturalWidth >= 160 || i.naturalHeight >= 100) add(src, i.naturalWidth, i.naturalHeight, i.alt);
        const zoom = i.getAttribute('data-zoom-image') || i.getAttribute('data-large') || i.getAttribute('data-src');
        if (zoom) add(new URL(zoom, location.href).href, 0, 0, 'zoom');
      });
      document.querySelectorAll('a[href]').forEach(a => {
        const h = a.getAttribute('href') || '';
        if (/\.(jpe?g|png|webp)(\?|$)/i.test(h)) add(new URL(h, location.href).href, 0, 0, 'linked image');
      });
      const jsonld = [];
      document.querySelectorAll('script[type="application/ld+json"]').forEach(s => jsonld.push(s.textContent || ''));
      return JSON.stringify({
        url: location.href,
        title: document.title || '',
        meta: meta,
        images: images.slice(0, 120),
        text: document.body ? document.body.innerText.slice(0, 80000) : '',
        jsonld: jsonld.slice(0, 12)
      });
    })()
    """#
}

/// WKWebView delegates (kept separate so the model can stay a plain @Observable).
@MainActor
final class BrowserDelegate: NSObject, WKNavigationDelegate, WKUIDelegate {
    var onChange: (() -> Void)?

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { onChange?() }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { onChange?() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onChange?() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { onChange?() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) { onChange?() }

    /// Open target=_blank links in the same view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}

struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

// MARK: - Window

struct WebImportView: View {
    @Environment(AppState.self) private var state
    @State private var model = WebImportModel()

    var body: some View {
        @Bindable var model = model
        HSplitView {
            VStack(spacing: 0) {
                browserBar
                Divider()
                ZStack {
                    WebViewHost(webView: model.webView)
                    if model.address.isEmpty { startPage }
                }
            }
            .frame(minWidth: 600)

            ImportPanel(model: model)
                .frame(minWidth: 320, idealWidth: 360, maxWidth: 480)
        }
        .sheet(item: $model.editor) { ctx in
            GearEditorView(context: ctx)
        }
    }

    private var browserBar: some View {
        @Bindable var model = model
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Picker("Search", selection: $model.site) {
                    ForEach(SearchSite.allCases) { s in Text(s.rawValue).tag(s) }
                }
                .labelsHidden()
                .frame(width: 140)
                TextField("Search for gear, e.g. “Allen & Heath DX168” or “Furman PL-8C”", text: $model.searchText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.search() }
                Button("Search") { model.search() }
            }
            HStack(spacing: 8) {
                Button { model.webView.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!model.canGoBack)
                Button { model.webView.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!model.canGoForward)
                Button {
                    if model.isLoading { model.webView.stopLoading() } else { model.webView.reload() }
                } label: {
                    Image(systemName: model.isLoading ? "xmark" : "arrow.clockwise")
                }
                TextField("Address", text: $model.address)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.go() }
                Button {
                    model.scan()
                } label: {
                    Label("Scan This Page", systemImage: "viewfinder")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.address.isEmpty || model.isLoading)
                .help("Open a product page, then scan it to pull in its name, specs and photos")
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
    }

    private var startPage: some View {
        VStack(spacing: 14) {
            Image(systemName: "globe").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("Find gear to import").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Label("Search B&H, Sweetwater, Full Compass or the web above.", systemImage: "1.circle")
                Label("Open the product's page.", systemImage: "2.circle")
                Label("Click “Scan This Page” — specs and photos appear on the right.", systemImage: "3.circle")
                Label("Pick front/rear photos and create the gear item.", systemImage: "4.circle")
            }
            Text("Tip: you can also drag any picture from this browser straight into a gear's photo well, or right-click › Copy Image and use Paste.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct ImportPanel: View {
    @Bindable var model: WebImportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import").font(.title2.bold())
            if let status = model.status {
                Text(status).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = model.suggestion {
                GroupBox("Detected — you can edit everything next") {
                    Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
                        row("Manufacturer", s.manufacturer.isEmpty ? "—" : s.manufacturer)
                        row("Model", s.model.isEmpty ? "—" : s.model)
                        row("Category", s.category.rawValue)
                        row("Rack units", s.rackUnits.map { "\($0)U" } ?? "not found (defaults to 1U)")
                        row("Width", s.width == .full ? "Full rack" : "\(s.width.shortLabel) rack (detected)")
                        row("Power", Fmt.num(s.powerWatts, suffix: " W"))
                        row("Weight", Fmt.num(s.weightLbs, digits: 1, suffix: " lb"))
                        row("Depth", Fmt.num(s.depthInches, digits: 1, suffix: "\""))
                        row("Price", Fmt.money(s.price))
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                GroupBox("Size in the rack") {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Width", selection: $model.width) {
                            ForEach(RackWidth.allCases) { w in Text(w == .full ? "Full 19\"" : "\(w.shortLabel) rack").tag(w) }
                        }
                        .pickerStyle(.segmented)
                        Stepper("Height: \(model.rackUnits)U", value: $model.rackUnits, in: 1...20)
                        if model.width != .full {
                            Text("\(RackWidth.gridColumns / model.width.columns) of these fit side by side in one rack space.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Text("Photos").font(.headline)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], spacing: 8) {
                        ForEach(s.images) { c in
                            CandidateTile(candidate: c,
                                          isFront: c.url == model.frontURL,
                                          isRear: c.url == model.rearURL)
                                .onTapGesture {
                                    if NSEvent.modifierFlags.contains(.option) {
                                        model.rearURL = model.rearURL == c.url ? nil : c.url
                                    } else {
                                        model.frontURL = model.frontURL == c.url ? nil : c.url
                                    }
                                }
                                .contextMenu {
                                    Button("Use as Front Panel") { model.frontURL = c.url }
                                    Button("Use as Rear Panel") { model.rearURL = c.url }
                                    if let u = URL(string: c.url) {
                                        Button("Open Image in Browser") { model.load(u) }
                                    }
                                }
                        }
                    }
                }
                Button {
                    Task { await model.createGear() }
                } label: {
                    HStack {
                        if model.working { ProgressView().controlSize(.small) }
                        Text("Create Gear Item…")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.working)
            } else {
                Text("Open a product page and click “Scan This Page”.")
                    .foregroundStyle(.secondary)
                Spacer()
                GroupBox("Good photo sources") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("• Retailer pages usually have a straight-on front shot; look in the gallery for the rear panel.")
                        Text("• Manufacturer sites often have the cleanest images and accurate power/depth specs (check the spec sheet PDF).")
                        Text("• Angled product shots are fine: after import, click Straighten… and drag the handles onto the panel's corners.")
                        Text("• You can pick the same photo for front and rear (click, then ⌥-click) and straighten each side separately.")
                    }
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).lineLimit(2)
        }
    }
}

struct CandidateTile: View {
    let candidate: ImageCandidate
    let isFront: Bool
    let isRear: Bool

    var body: some View {
        VStack(spacing: 2) {
            AsyncImage(url: URL(string: candidate.url)) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fit)
                case .failure:
                    // Upgraded URL failed — try the original rendition.
                    if let f = candidate.fallbackURL, let u = URL(string: f) {
                        AsyncImage(url: u) { img in
                            img.resizable().aspectRatio(contentMode: .fit)
                        } placeholder: {
                            Image(systemName: "photo").foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName: "photo").foregroundStyle(.secondary)
                    }
                default:
                    ProgressView()
                }
            }
            .frame(height: 80)
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isFront ? Color.accentColor : (isRear ? Color.purple : Color.secondary.opacity(0.3)),
                            lineWidth: isFront || isRear ? 3 : 1)
            )
            .overlay(alignment: .topLeading) {
                if isFront || isRear {
                    Text(isFront ? "FRONT" : "REAR")
                        .font(.caption2.bold())
                        .padding(.horizontal, 4)
                        .background(isFront ? Color.accentColor : Color.purple)
                        .foregroundStyle(.white)
                        .padding(4)
                }
            }
            Text(candidate.source).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .contentShape(Rectangle())
    }
}
