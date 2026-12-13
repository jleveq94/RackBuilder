import SwiftUI
import UniformTypeIdentifiers
import RackCore

struct GearEditorView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let context: GearEditorContext

    @State private var gear: GearItem
    @State private var depth: String
    @State private var weight: String
    @State private var watts: String
    @State private var btu: String
    @State private var price: String
    @State private var tint: Color
    @State private var syncOther = true

    init(context: GearEditorContext) {
        self.context = context
        let g = context.gear
        _gear = State(initialValue: g)
        _depth = State(initialValue: Fmt.text(g.depthInches))
        _weight = State(initialValue: Fmt.text(g.weightLbs))
        _watts = State(initialValue: Fmt.text(g.powerWatts))
        _btu = State(initialValue: Fmt.text(g.heatBTU))
        _price = State(initialValue: Fmt.text(g.price))
        _tint = State(initialValue: Color(hex: g.tintHex))
    }

    private var inProject: Bool { state.project.gear(id: gear.id) != nil }
    private var inLibrary: Bool { state.library.contains { $0.id == gear.id } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                details
                    .frame(width: 400)
                Divider()
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    HStack(alignment: .top, spacing: 16) {
                        ImageWell(title: "Front Panel", data: $gear.frontImage)
                        ImageWell(title: "Rear Panel", data: $gear.rearImage)
                    }
                    PortsEditor(ports: $gear.ports)
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(minWidth: 1100, minHeight: 760)
    }

    // MARK: Sections

    private var details: some View {
        Form {
            Section("Identity") {
                TextField("Manufacturer", text: $gear.manufacturer)
                TextField("Model", text: $gear.model)
                Picker("Category", selection: $gear.category) {
                    ForEach(GearCategory.allCases) { c in Label(c.rawValue, systemImage: c.symbolName).tag(c) }
                }
                TextField("Product page URL", text: $gear.productURL)
            }
            Section("Physical") {
                Stepper(value: $gear.rackUnits, in: 1...20) {
                    LabeledContent("Rack units (height)", value: "\(gear.rackUnits)U")
                }
                Picker("Width", selection: $gear.width) {
                    ForEach(RackWidth.allCases) { w in Text(w.label).tag(w) }
                }
                .pickerStyle(.segmented)
                if gear.width != .full {
                    Text("Up to \(RackWidth.gridColumns / gear.width.columns) of these fit side by side in one rack space. Mount them on a shelf or a rack kit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle("Shelf / tray — other gear can sit on it", isOn: $gear.holdsGear)
                TextField("Depth (in)", text: $depth, prompt: Text("needed for front/rear sharing"))
                TextField("Weight (lb)", text: $weight)
                ColorPicker("Placeholder color", selection: $tint, supportsOpacity: false)
            }
            Section("Power & Cost") {
                TextField("Power draw (W)", text: $watts, prompt: Text("typical or max consumption"))
                TextField("Heat (BTU/hr)", text: $btu, prompt: Text(autoBTU))
                TextField("Price", text: $price)
            }
            Section("Notes") {
                TextField("Notes", text: $gear.notes, axis: .vertical)
                    .lineLimit(3...10)
            }
        }
        .formStyle(.grouped)
    }

    private var autoBTU: String {
        if let w = Fmt.parse(watts) { return "auto: \(Fmt.num(w * 3.412)) from watts" }
        return "auto from watts"
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Rack Preview").font(.headline)
            HStack(spacing: 12) {
                GearFaceView(gear: previewGear, scale: 18)
                    .frame(width: 342 * CGFloat(gear.width.fraction), height: 31.5 * CGFloat(gear.rackUnits))
                    .frame(width: 342, alignment: .leading)
                GearFaceView(gear: previewGear, showingRear: true, scale: 18)
                    .frame(width: 342 * CGFloat(gear.width.fraction), height: 31.5 * CGFloat(gear.rackUnits))
                    .frame(width: 342, alignment: .leading)
            }
            Text(gear.width == .full
                 ? "Photos are stretched to the 19\" × \(gear.rackUnits)U slot. Use Auto-Trim or Crop so the image is just the faceplate, ears included."
                 : "Photos are stretched to a \(gear.width.shortLabel)-rack × \(gear.rackUnits)U slot. Crop to just the front panel.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var previewGear: GearItem {
        var g = gear
        g.tintHex = tint.hexString
        return g
    }

    private var footer: some View {
        HStack {
            switch context.target {
            case .library:
                if inProject {
                    Toggle("Also update this item in the open project", isOn: $syncOther)
                }
            case .project:
                Toggle(inLibrary ? "Also update the library copy" : "Also add to the gear library", isOn: $syncOther)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(context.isNew ? "Add to Library" : "Save") { save() }
                .keyboardShortcut(.defaultAction)
                .disabled(gear.manufacturer.trimmingCharacters(in: .whitespaces).isEmpty &&
                          gear.model.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(14)
    }

    private func save() {
        var g = gear
        g.depthInches = Fmt.parse(depth)
        g.weightLbs = Fmt.parse(weight)
        g.powerWatts = Fmt.parse(watts)
        g.heatBTU = Fmt.parse(btu)
        g.price = Fmt.parse(price)
        g.tintHex = tint.hexString
        switch context.target {
        case .library:
            state.saveGear(g, toLibrary: true, toProject: syncOther)
        case .project:
            state.saveGear(g, toLibrary: syncOther, toProject: true)
        }
        dismiss()
    }
}

// MARK: - Image well

struct ImageWell: View {
    let title: String
    @Binding var data: Data?
    @State private var targeted = false
    @State private var cropping = false
    @State private var straightening = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor))
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.4),
                                  style: StrokeStyle(lineWidth: targeted ? 3 : 1, dash: data == nil ? [5] : []))
                if let data, let img = NSImage(data: data) {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(8)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.plus").font(.title)
                        Text("Drop an image here (from Finder, Safari or the import browser), paste, or choose a file")
                            .font(.caption)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .padding()
                }
                if busy { ProgressView() }
            }
            .frame(height: 130)
            .onDrop(of: [.fileURL, .image, .url], isTargeted: $targeted) { providers in
                busy = true
                ImageTools.load(from: providers) { result in
                    busy = false
                    if let result { data = result } else { NSSound.beep() }
                }
                return true
            }

            HStack(spacing: 6) {
                Button("Choose…") { if let d = ImageTools.chooseFile() { data = d } }
                Button("Paste") {
                    if let d = ImageTools.fromPasteboard() { data = d } else { NSSound.beep() }
                }
                Button("Straighten…") { straightening = true }
                    .disabled(data == nil)
                    .help("Flatten a panel photographed at an angle into a straight-on view")
                Menu("Adjust") {
                    Button("Auto-Trim Margins") {
                        if let d = data, let t = ImageTools.autoTrim(d) { data = t } else { NSSound.beep() }
                    }
                    Button("Crop…") { cropping = true }
                    Button("Rotate 90°") {
                        if let d = data, let r = ImageTools.rotateClockwise(d) { data = r }
                    }
                }
                .fixedSize()
                .disabled(data == nil)
                .help("Trim, crop or rotate the photo")
                Spacer(minLength: 0)
                Button(role: .destructive) { data = nil } label: { Image(systemName: "trash") }
                    .disabled(data == nil)
            }
            .controlSize(.small)
            .sheet(isPresented: $straightening) {
                if let d = data {
                    StraightenSheet(data: d) { flat in data = flat }
                }
            }
        }
        .sheet(isPresented: $cropping) {
            if let d = data {
                CropSheet(data: d) { cropped in data = cropped }
            }
        }
    }
}

struct CropSheet: View {
    let data: Data
    let onCrop: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selection: CGRect? = nil
    @State private var imageFrame: CGRect = .zero

    var body: some View {
        VStack(spacing: 12) {
            Text("Drag a box around the rack face (include the rack ears).")
                .font(.headline)
            GeometryReader { geo in
                let img = NSImage(data: data)
                let size = img?.size ?? CGSize(width: 1, height: 1)
                let fitted = fit(size, in: geo.size)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.05)
                    if let img {
                        Image(nsImage: img)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .offset(x: fitted.minX, y: fitted.minY)
                    }
                    if let sel = selection {
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.15))
                            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 2))
                            .frame(width: sel.width, height: sel.height)
                            .offset(x: sel.minX, y: sel.minY)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { v in
                            let r = CGRect(x: min(v.startLocation.x, v.location.x),
                                           y: min(v.startLocation.y, v.location.y),
                                           width: abs(v.location.x - v.startLocation.x),
                                           height: abs(v.location.y - v.startLocation.y))
                            let clipped = r.intersection(fitted)
                            selection = clipped.isNull || clipped.isEmpty ? nil : clipped
                        }
                )
                .onAppear { imageFrame = fitted }
                .onChange(of: geo.size) { _, newSize in
                    imageFrame = fit(size, in: newSize)
                    selection = nil
                }
            }
            HStack {
                Button("Reset") { selection = nil }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Crop") {
                    guard let sel = selection, imageFrame.width > 0, imageFrame.height > 0 else { return }
                    let norm = CGRect(x: (sel.minX - imageFrame.minX) / imageFrame.width,
                                      y: (sel.minY - imageFrame.minY) / imageFrame.height,
                                      width: sel.width / imageFrame.width,
                                      height: sel.height / imageFrame.height)
                    if let out = ImageTools.crop(data, to: norm) {
                        onCrop(out)
                        dismiss()
                    } else {
                        NSSound.beep()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selection == nil)
            }
        }
        .padding(20)
        .frame(width: 1000, height: 680)
    }

    private func fit(_ image: CGSize, in box: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let s = min(box.width / image.width, box.height / image.height)
        let w = image.width * s, h = image.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }
}

// MARK: - Ports

struct PortsEditor: View {
    @Binding var ports: [GearPort]
    @State private var showBulk = false
    @State private var bulkName = "Input"
    @State private var bulkStart = 1
    @State private var bulkCount = 8
    @State private var bulkKind: PortKind = .xlr
    @State private var bulkDirection: PortDirection = .input
    @State private var bulkFace: RackFace = .rear

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Ports & Connectors").font(.headline)
                Text("\(ports.count)").foregroundStyle(.secondary)
                Spacer()
                Menu("Quick Add") {
                    Button("AC Power Inlet (IEC)") { add("AC Inlet", .iec, .input) }
                    Button("powerCON Inlet") { add("powerCON In", .powerCON, .input) }
                    Button("Network (RJ45)") { add("Network", .rj45, .bidirectional) }
                    Button("Dante Primary + Secondary") {
                        add("Dante Primary", .rj45, .bidirectional)
                        add("Dante Secondary", .rj45, .bidirectional)
                    }
                    Button("SDI In + Out") { add("SDI In", .sdi, .input); add("SDI Out", .sdi, .output) }
                    Button("HDMI In + Out") { add("HDMI In", .hdmi, .input); add("HDMI Out", .hdmi, .output) }
                    Button("Wordclock In + Out") {
                        add("Wordclock In", .wordclock, .input)
                        add("Wordclock Out", .wordclock, .output)
                    }
                    Button("Antenna A + B") { add("Antenna A", .antenna, .input); add("Antenna B", .antenna, .input) }
                    Button("USB") { add("USB", .usb, .bidirectional) }
                }
                .fixedSize()
                Button("Add Several…") { showBulk = true }
                    .popover(isPresented: $showBulk, arrowEdge: .bottom) { bulkForm }
                Button { add("Port \(ports.count + 1)", .xlr, .input) } label: { Image(systemName: "plus") }
            }
            .controlSize(.small)

            List {
                ForEach($ports) { $port in
                    HStack(spacing: 6) {
                        TextField("Name", text: $port.name)
                            .frame(minWidth: 110)
                        Picker("Type", selection: $port.kind) {
                            ForEach(PortKind.allCases) { k in Text(k.rawValue).tag(k) }
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        Picker("Direction", selection: $port.direction) {
                            ForEach(PortDirection.allCases) { d in Text(d.rawValue).tag(d) }
                        }
                        .labelsHidden()
                        .frame(width: 80)
                        Picker("Panel", selection: $port.face) {
                            ForEach(RackFace.allCases) { f in Text(f.rawValue).tag(f) }
                        }
                        .labelsHidden()
                        .frame(width: 72)
                        Button {
                            let id = port.id
                            ports.removeAll { $0.id == id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onMove { from, to in ports.move(fromOffsets: from, toOffset: to) }
            }
            .frame(minHeight: 180)
            .overlay {
                if ports.isEmpty {
                    Text("Add the inputs, outputs, network and power connectors you'll want to cable up.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
        }
    }

    private func add(_ name: String, _ kind: PortKind, _ dir: PortDirection) {
        ports.append(GearPort(name: name, kind: kind, direction: dir, face: .rear))
    }

    private var bulkForm: some View {
        Form {
            TextField("Base name", text: $bulkName)
            Stepper("Start at \(bulkStart)", value: $bulkStart, in: 0...512)
            Stepper("Count: \(bulkCount)", value: $bulkCount, in: 1...128)
            Picker("Type", selection: $bulkKind) {
                ForEach(PortKind.allCases) { k in Text(k.rawValue).tag(k) }
            }
            Picker("Direction", selection: $bulkDirection) {
                ForEach(PortDirection.allCases) { d in Text(d.rawValue).tag(d) }
            }
            Picker("Panel", selection: $bulkFace) {
                ForEach(RackFace.allCases) { f in Text(f.rawValue).tag(f) }
            }
            HStack {
                Text("Creates “\(bulkName) \(bulkStart)” … “\(bulkName) \(bulkStart + bulkCount - 1)”")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Add") {
                    ports += GearPort.series(base: bulkName, start: bulkStart, count: bulkCount,
                                         kind: bulkKind, direction: bulkDirection, face: bulkFace)
                    showBulk = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
    }
}
