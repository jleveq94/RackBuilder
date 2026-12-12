import Foundation

/// What the in-app browser extracts from the page the user is looking at.
public struct PageScrape: Codable, Sendable {
    public var url: String
    public var title: String
    public var meta: [String: String]
    public var images: [ScrapedImage]
    public var text: String
    public var jsonld: [String]

    public init(url: String, title: String, meta: [String: String] = [:], images: [ScrapedImage] = [],
                text: String = "", jsonld: [String] = []) {
        self.url = url
        self.title = title
        self.meta = meta
        self.images = images
        self.text = text
        self.jsonld = jsonld
    }
}

public struct ScrapedImage: Codable, Hashable, Sendable {
    public var src: String
    public var width: Double
    public var height: Double
    public var alt: String
    public init(src: String, width: Double = 0, height: Double = 0, alt: String = "") {
        self.src = src
        self.width = width
        self.height = height
        self.alt = alt
    }
}

public struct ImageCandidate: Identifiable, Hashable, Sendable {
    public var id: String { url }
    /// Best-guess highest-resolution URL.
    public var url: String
    /// Original URL to fall back to if the upgraded one fails.
    public var fallbackURL: String?
    public var width: Double
    public var height: Double
    public var source: String

    /// Rack gear photos are wide and short; this helps rank them.
    public var aspect: Double { height > 0 ? width / height : 0 }
}

public struct ImportSuggestion: Sendable {
    public var pageURL: String
    public var name: String
    public var manufacturer: String
    public var model: String
    public var category: GearCategory
    public var rackUnits: Int?
    public var powerWatts: Double?
    public var weightLbs: Double?
    public var depthInches: Double?
    public var price: Double?
    /// Full, half or third rack width (detected from the title/specs; user can override).
    public var width: RackWidth = .full
    public var images: [ImageCandidate]

    /// Builds a library item (without images, which the app downloads).
    public func makeGear() -> GearItem {
        var notes = "Imported from \(pageURL)."
        notes += " Specs were auto-detected — verify rack units, power and depth."
        return GearItem(manufacturer: manufacturer, model: model, category: category,
                        rackUnits: rackUnits ?? 1, depthInches: depthInches, weightLbs: weightLbs,
                        powerWatts: powerWatts, price: price, productURL: pageURL, notes: notes,
                        width: width)
    }
}

/// Heuristic extraction of product data from a retailer or manufacturer page
/// (B&H, Sweetwater, Full Compass, manufacturer sites…). Everything it finds
/// is a suggestion the user confirms in the gear editor.
public enum ProductPageParser {

    public static let knownManufacturers: [String] = [
        "Allen & Heath", "Behringer", "Midas", "Yamaha", "DiGiCo", "Soundcraft", "PreSonus", "QSC",
        "Shure", "Sennheiser", "Audio-Technica", "Blackmagic Design", "Roland", "Furman", "Middle Atlantic",
        "Netgear", "Ubiquiti", "Cisco", "Luminex", "Crown", "Powersoft", "Lab.gruppen", "dbx", "BSS", "Biamp",
        "Symetrix", "Focusrite", "Audinate", "Ross Video", "AJA", "Datavideo", "Clear-Com", "RTS", "ETC",
        "Chauvet", "Apple", "Tascam", "Denon", "Marantz", "JoeCo", "Waves", "Avid", "Solid State Logic", "SSL",
        "Rane", "Radial Engineering", "Radial", "Whirlwind", "Rolls", "ART", "Lectrosonics", "Wisycom",
        "Galaxy Audio", "Mackie", "Dante", "Atlas Sound", "Gator", "SKB", "Odyssey", "Penn Elcom", "APC",
        "CyberPower", "Tripp Lite", "Eaton", "Panasonic", "Sony", "Canon", "Magewell", "Epiphan", "Teradek",
        "Decimator", "Kramer", "Extron", "Atlona", "Crestron", "Pathway", "Obsidian", "Lightware", "Ultimate Ears",
        "Bose Professional", "Bose", "JBL", "d&b audiotechnik", "L-Acoustics", "Meyer Sound", "Danley",
        "Electro-Voice", "Dynacord", "Powersoft", "Martin", "DPA", "Countryman", "Riedel", "Green-GO", "Unity",
        "Hollyland", "Elgato", "Black Box", "Middle Atlantic Products", "Liberty AV", "Rack Solutions",
    ]

    // MARK: Entry point

    public static func suggest(from page: PageScrape) -> ImportSuggestion {
        let product = findJSONLDProduct(in: page.jsonld)
        let text = page.text

        // Name
        var rawName = (product?["name"] as? String)
            ?? page.meta["og:title"] ?? page.meta["twitter:title"] ?? page.title
        rawName = cleanTitle(rawName)

        // Manufacturer
        var manufacturer = brand(from: product) ?? page.meta["product:brand"] ?? page.meta["og:brand"] ?? ""
        if manufacturer.isEmpty { manufacturer = guessManufacturer(in: rawName) ?? "" }
        manufacturer = manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)

        // Model
        var model = rawName
        if !manufacturer.isEmpty, model.lowercased().hasPrefix(manufacturer.lowercased()) {
            model = String(model.dropFirst(manufacturer.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if model.isEmpty, let mpn = (product?["mpn"] as? String) ?? (product?["model"] as? String) {
            model = mpn
        }

        // Price
        var price = number(page.meta["product:price:amount"]) ?? number(page.meta["og:price:amount"])
        if price == nil, let offers = product?["offers"] { price = offerPrice(offers) }
        if price == nil, let m = firstMatch(#"\$\s?([\d,]+\.\d{2})"#, in: text) { price = number(m[1]) }

        let specsText = rawName + "\n" + text

        return ImportSuggestion(
            pageURL: page.url,
            name: rawName,
            manufacturer: manufacturer,
            model: model,
            category: guessCategory(rawName + " " + (product?["category"] as? String ?? "")),
            rackUnits: rackUnits(title: rawName, text: text),
            powerWatts: powerWatts(in: specsText),
            weightLbs: weightLbs(in: specsText),
            depthInches: depthInches(in: specsText),
            price: price,
            width: rackWidth(title: rawName, text: text),
            images: imageCandidates(page: page, product: product)
        )
    }

    // MARK: Title / brand

    public static func cleanTitle(_ title: String) -> String {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" | ", " – ", " — "] {
            if let r = t.range(of: sep) { t = String(t[..<r.lowerBound]) }
        }
        // Trailing " - Sweetwater", " - B&H Photo Video" etc.
        if let m = firstMatch(#"^(.*?)\s+-\s+(B&H|Sweetwater|Full Compass|Amazon|Guitar Center|Thomann)\b.*$"#, in: t) {
            t = m[1]
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func guessManufacturer(in name: String) -> String? {
        let lower = name.lowercased()
        // Longest match first so "Radial Engineering" beats "Radial".
        for m in knownManufacturers.sorted(by: { $0.count > $1.count }) where lower.hasPrefix(m.lowercased()) {
            return m
        }
        return name.split(separator: " ").first.map(String.init)
    }

    static func brand(from product: [String: Any]?) -> String? {
        guard let b = product?["brand"] else { return nil }
        if let s = b as? String { return s }
        if let d = b as? [String: Any] { return d["name"] as? String }
        if let a = b as? [[String: Any]] { return a.first?["name"] as? String }
        return nil
    }

    // MARK: Specs

    public static func rackUnits(title: String, text: String) -> Int? {
        let patterns = [
            #"rack\s*(?:units?|height|spaces?|size)\s*[:\-]?\s*(\d{1,2})\b"#,
            #"\b(\d{1,2})\s*-?\s*(?:RU|rack\s*units?|rack\s*spaces?)\b"#,
            #"\b(\d{1,2})U\b"#,
        ]
        for source in [title, text] {
            for p in patterns {
                if let m = firstMatch(p, in: source), let v = Int(m[1]), (1...20).contains(v) { return v }
            }
        }
        if title.lowercased().contains("half rack") || title.lowercased().contains("half-rack") { return 1 }
        return nil
    }

    /// Detects half-rack and third-rack gear ("half-rack", "1/2 rack width", "1/3 rack"…).
    public static func rackWidth(title: String, text: String) -> RackWidth {
        let third = #"\b(?:third|one[- ]third|1/3)[- ]?(?:rack|width|19)"#
        let half = #"\b(?:half|1/2)[- ]?(?:rack|width|19)"#
        for source in [title, text] {
            if firstMatch(third, in: source) != nil { return .third }
            if firstMatch(half, in: source) != nil { return .half }
        }
        return .full
    }

    public static func powerWatts(in text: String) -> Double? {
        let patterns = [
            #"power\s*consumption[^\n\d]{0,40}?([\d,]+(?:\.\d+)?)\s*(?:W|watts)\b"#,
            #"(?:max(?:imum)?\s+)?power\s*(?:draw|usage)[^\n\d]{0,30}?([\d,]+(?:\.\d+)?)\s*(?:W|watts)\b"#,
            #"maximum\s*power[^\n\d]{0,30}?([\d,]+(?:\.\d+)?)\s*(?:W|watts)\b"#,
        ]
        for p in patterns {
            if let m = firstMatch(p, in: text), let v = number(m[1]), v > 0, v < 20000 { return v }
        }
        return nil
    }

    public static func weightLbs(in text: String) -> Double? {
        guard let m = firstMatch(#"weight[^\n\d]{0,30}?([\d.]+)\s*(lb|lbs|pounds|kg|kilograms)\b"#, in: text),
              let v = number(m[1]) else { return nil }
        let unit = m[2].lowercased()
        return unit.hasPrefix("k") ? (v * 2.20462 * 10).rounded() / 10 : v
    }

    public static func depthInches(in text: String) -> Double? {
        if let m = firstMatch(#"depth[^\n\d]{0,30}?([\d.]+)\s*("|”|in\b|inch|inches|mm|cm)"#, in: text),
           let v = number(m[1]) {
            return toInches(v, unit: m[2])
        }
        if let m = firstMatch(#"([\d.]+)\s*x\s*([\d.]+)\s*x\s*([\d.]+)\s*("|”|in\b|inches|mm|cm)"#, in: text),
           let v = number(m[3]) {
            return toInches(v, unit: m[4])
        }
        return nil
    }

    static func toInches(_ v: Double, unit: String) -> Double {
        let u = unit.lowercased()
        let inches: Double
        if u.hasPrefix("mm") { inches = v / 25.4 }
        else if u.hasPrefix("cm") { inches = v / 2.54 }
        else { inches = v }
        return (inches * 10).rounded() / 10
    }

    public static func guessCategory(_ name: String) -> GearCategory {
        let n = name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if has("power conditioner", "ups", "pdu", "power distribution", "sequencer", "battery backup") { return .power }
        if has("patch panel", "patchbay", "patch bay") { return .patch }
        if has("blank panel", "vent panel", "rack shelf", "shelf", "drawer", "lacing bar", "brush") { return .accessory }
        if has("atem", "video switcher", "production switcher", "videohub", "video router", "matrix switcher") { return .videoSwitcher }
        if has("converter", "scaler", "decimator", "distribution amplifier", "frame sync") { return .videoConverter }
        if has("hyperdeck", "recorder", "media player", "playback") { return .recording }
        if has("encoder", "streaming", "webpresenter", "decoder") { return .streaming }
        if has("in-ear", "iem", "wireless", "receiver", "transmitter", "antenna") { return .wireless }
        if has("intercom", "base station", "partyline", "beltpack") { return .intercom }
        if has("dmx", "lighting", "artnet", "art-net", "sacn") { return .lighting }
        if has("network switch", "ethernet switch", "gigabit", "poe", "managed switch", "router", "firewall") { return .networking }
        if has("stage box", "stagebox", "mixrack", "i/o", "expander", "audio interface", "dante interface", "snake") { return .stageBox }
        if has("mixer", "mixing console", "console", "digital mixer") { return .audioMixer }
        if has("amplifier", "power amp", " amp ") { return .amplifier }
        if has("processor", "dsp", "loudspeaker management", "equalizer", "compressor", "feedback") { return .dsp }
        if has("mac mini", "computer", "server", "pc ") { return .computer }
        return .other
    }

    // MARK: Images

    public static func imageCandidates(page: PageScrape, product: [String: Any]?) -> [ImageCandidate] {
        var list: [ImageCandidate] = []
        var seen = Set<String>()
        func add(_ raw: String, w: Double = 0, h: Double = 0, source: String) {
            guard let abs = absolute(raw, base: page.url) else { return }
            let upgraded = upgradeResolution(abs)
            guard !seen.contains(upgraded), !seen.contains(abs) else { return }
            seen.insert(upgraded)
            seen.insert(abs)
            list.append(ImageCandidate(url: upgraded, fallbackURL: upgraded == abs ? nil : abs,
                                       width: w, height: h, source: source))
        }
        if let product {
            for url in imageURLs(product["image"]) { add(url, source: "Product data") }
        }
        if let og = page.meta["og:image"] { add(og, source: "Page preview") }
        let lowerPriority = page.images
            .filter { !isLikelyJunk($0.src) }
            .sorted { $0.width * $0.height > $1.width * $1.height }
        for img in lowerPriority {
            add(img.src, w: img.width, h: img.height, source: img.alt.isEmpty ? "Page image" : img.alt)
        }
        return Array(list.prefix(60))
    }

    static func imageURLs(_ value: Any?) -> [String] {
        if let s = value as? String { return [s] }
        if let a = value as? [Any] { return a.flatMap { imageURLs($0) } }
        if let d = value as? [String: Any] {
            if let u = d["contentUrl"] as? String { return [u] }
            if let u = d["url"] as? String { return [u] }
        }
        return []
    }

    static func isLikelyJunk(_ src: String) -> Bool {
        let s = src.lowercased()
        return ["logo", "sprite", "icon", "badge", "pixel", "tracking", "avatar", "rating", "flag", ".svg"]
            .contains { s.contains($0) }
    }

    static func absolute(_ raw: String, base: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("data:") else { return nil }
        if let url = URL(string: trimmed, relativeTo: URL(string: base)) {
            return url.absoluteURL.absoluteString
        }
        return nil
    }

    /// Asks retailers' CDNs for their largest rendition where the URL pattern is known.
    public static func upgradeResolution(_ url: String) -> String {
        var u = url
        if u.contains("bhphotovideo.com") {
            u = replace(#"/images/images\d+x\d+/"#, in: u, with: "/images/images2500x2500/")
            u = replace(#"/images/(?:smallimages|thumbnails|largeimages)/"#, in: u, with: "/images/images2500x2500/")
        }
        return u
    }

    // MARK: JSON-LD

    public static func findJSONLDProduct(in blobs: [String]) -> [String: Any]? {
        for blob in blobs {
            guard let data = blob.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { continue }
            if let p = findProduct(obj) { return p }
        }
        return nil
    }

    static func findProduct(_ obj: Any) -> [String: Any]? {
        if let d = obj as? [String: Any] {
            if isProductType(d["@type"]) { return d }
            if let graph = d["@graph"], let p = findProduct(graph) { return p }
            if let main = d["mainEntity"], let p = findProduct(main) { return p }
        } else if let a = obj as? [Any] {
            for item in a { if let p = findProduct(item) { return p } }
        }
        return nil
    }

    static func isProductType(_ t: Any?) -> Bool {
        if let s = t as? String { return s == "Product" || s == "ProductModel" || s == "IndividualProduct" }
        if let a = t as? [String] { return a.contains("Product") }
        return false
    }

    static func offerPrice(_ offers: Any) -> Double? {
        if let d = offers as? [String: Any] {
            if let p = d["price"] { return number(p) }
            if let p = d["lowPrice"] { return number(p) }
        }
        if let a = offers as? [Any] { return a.lazy.compactMap { offerPrice($0) }.first }
        return nil
    }

    // MARK: Utilities

    static func number(_ any: Any?) -> Double? {
        if let d = any as? Double { return d }
        if let i = any as? Int { return Double(i) }
        if let n = any as? NSNumber { return n.doubleValue }
        guard let s = any as? String else { return nil }
        let cleaned = s.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        return Double(cleaned)
    }

    /// Returns the full match and capture groups of the first case-insensitive match.
    public static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
    }

    static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let ns = text as NSString
        return re.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length),
                                           withTemplate: template)
    }
}

/// Places the importer can search. The user browses them in the built-in
/// browser exactly as they would in Safari and imports one product at a time.
public enum SearchSite: String, CaseIterable, Identifiable, Sendable {
    case bh = "B&H Photo"
    case sweetwater = "Sweetwater"
    case fullCompass = "Full Compass"
    case googleImages = "Google Images"
    case web = "Web Search"

    public var id: String { rawValue }

    public func searchURL(for query: String) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
            .addingPercentEncoding(withAllowedCharacters: allowed) ?? query
        switch self {
        case .bh: return URL(string: "https://www.bhphotovideo.com/c/search?q=\(q)")
        case .sweetwater: return URL(string: "https://www.sweetwater.com/store/search.php?s=\(q)")
        case .fullCompass: return URL(string: "https://www.fullcompass.com/search?q=\(q)")
        case .googleImages: return URL(string: "https://www.google.com/search?udm=2&q=\(q)%20rack%20front%20panel")
        case .web: return URL(string: "https://duckduckgo.com/?q=\(q)")
        }
    }
}
