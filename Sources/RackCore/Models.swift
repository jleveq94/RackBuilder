import Foundation

// MARK: - Decoding helper

extension KeyedDecodingContainer {
    /// Decodes a value if present, falling back to a default. Keeps old files
    /// readable as new fields are added to the model.
    func decode<T: Decodable>(_ key: Key, default value: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? value
    }

    /// Decodes an array, skipping elements that fail instead of dropping the
    /// whole list (one bad cable shouldn't wipe every rack).
    func decodeLossy<T: Decodable>(_ key: Key) -> [T] {
        ((try? decodeIfPresent([Lossy<T>].self, forKey: key)) ?? nil)?.compactMap(\.value) ?? []
    }
}

private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

// MARK: - Enumerations

public enum RackFace: String, Codable, CaseIterable, Identifiable, Sendable {
    case front = "Front"
    case rear = "Rear"
    public var id: String { rawValue }
    public var opposite: RackFace { self == .front ? .rear : .front }
}

public enum GearCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case audioMixer = "Audio Mixer / Console"
    case stageBox = "Stage Box / Audio I/O"
    case amplifier = "Amplifier"
    case dsp = "DSP / Processor"
    case wireless = "Wireless Mic / IEM"
    case networking = "Network Switch / Router"
    case videoSwitcher = "Video Switcher / Router"
    case videoConverter = "Video Converter / Scaler"
    case recording = "Recorder / Playback"
    case streaming = "Streaming / Encoder"
    case computer = "Computer / Server"
    case lighting = "Lighting Control"
    case intercom = "Intercom"
    case power = "Power / UPS / PDU"
    case patch = "Patch Panel"
    case accessory = "Shelf / Drawer / Panel"
    case other = "Other"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .audioMixer: return "slider.vertical.3"
        case .stageBox: return "cable.connector"
        case .amplifier: return "speaker.wave.3"
        case .dsp: return "waveform"
        case .wireless: return "antenna.radiowaves.left.and.right"
        case .networking: return "network"
        case .videoSwitcher: return "rectangle.split.3x3"
        case .videoConverter: return "arrow.left.arrow.right"
        case .recording: return "record.circle"
        case .streaming: return "dot.radiowaves.up.forward"
        case .computer: return "desktopcomputer"
        case .lighting: return "lightbulb"
        case .intercom: return "headphones"
        case .power: return "bolt"
        case .patch: return "square.grid.3x2"
        case .accessory: return "tray"
        case .other: return "shippingbox"
        }
    }

    /// Default placeholder faceplate color.
    public var defaultTint: String {
        switch self {
        case .audioMixer, .stageBox, .dsp: return "#2F3A4A"
        case .amplifier: return "#1E1E1E"
        case .wireless: return "#3A3F44"
        case .networking: return "#25507A"
        case .videoSwitcher, .videoConverter, .recording, .streaming: return "#2B2B30"
        case .computer: return "#4A4A4F"
        case .lighting: return "#4A2F2F"
        case .intercom: return "#3B3A2A"
        case .power: return "#202020"
        case .patch: return "#151515"
        case .accessory: return "#111111"
        case .other: return "#3C3C3C"
        }
    }
}

public enum PortKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case xlr = "XLR"
    case trs = "1/4\" TRS"
    case ts = "1/4\" TS"
    case rca = "RCA"
    case speakon = "speakON"
    case rj45 = "RJ45 / etherCON"
    case fiber = "Fiber (opticalCON/LC)"
    case sdi = "SDI (BNC)"
    case hdmi = "HDMI"
    case displayPort = "DisplayPort"
    case usb = "USB"
    case wordclock = "BNC (Wordclock/Ref)"
    case antenna = "Antenna (BNC/TNC)"
    case midi = "MIDI"
    case dsub = "D-Sub / DB25"
    case iec = "IEC (C13/C14/C19/C20)"
    case powerCON = "powerCON"
    case nema = "NEMA Outlet"
    case other = "Other"
    public var id: String { rawValue }

    public var isPower: Bool { self == .iec || self == .powerCON || self == .nema }
}

public enum PortDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case input = "Input"
    case output = "Output"
    case bidirectional = "I/O"
    public var id: String { rawValue }
}

public enum CableType: String, Codable, CaseIterable, Identifiable, Sendable {
    case xlr = "XLR (Mic/Line)"
    case trs = "TRS"
    case ts = "TS (Instrument)"
    case rca = "RCA"
    case speaker = "Speaker (speakON)"
    case cat6 = "Cat6 / etherCON"
    case fiber = "Fiber"
    case sdi = "SDI Coax"
    case hdmi = "HDMI"
    case usb = "USB"
    case multicore = "Multicore / Snake"
    case dsub = "DB25 Snake"
    case coax = "Coax (Antenna/Wordclock)"
    case power = "Power Cord"
    case other = "Other"
    public var id: String { rawValue }

    public static func suggested(for kind: PortKind) -> CableType {
        switch kind {
        case .xlr: return .xlr
        case .trs: return .trs
        case .ts: return .ts
        case .rca: return .rca
        case .speakon: return .speaker
        case .rj45: return .cat6
        case .fiber: return .fiber
        case .sdi: return .sdi
        case .hdmi: return .hdmi
        case .displayPort: return .other
        case .usb: return .usb
        case .wordclock, .antenna: return .coax
        case .midi: return .other
        case .dsub: return .dsub
        case .iec, .powerCON, .nema: return .power
        case .other: return .other
        }
    }
}

public enum CableColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case black = "Black", gray = "Gray", white = "White", red = "Red", orange = "Orange"
    case yellow = "Yellow", green = "Green", blue = "Blue", purple = "Purple", pink = "Pink", brown = "Brown"
    public var id: String { rawValue }
    public var hex: String {
        switch self {
        case .black: return "#1A1A1A"
        case .gray: return "#8A8A8A"
        case .white: return "#F2F2F2"
        case .red: return "#D0312D"
        case .orange: return "#F28C28"
        case .yellow: return "#F4D03F"
        case .green: return "#2E9E4F"
        case .blue: return "#2F6FD6"
        case .purple: return "#8E44AD"
        case .pink: return "#E86AA6"
        case .brown: return "#7B4B2A"
        }
    }
}

/// Horizontal size of a device. Positions are measured in twelfths of the
/// 19" rail width so halves and thirds can share a rack space, and either can
/// sit centered. (Raw values are kept from the original sixths-based format.)
public enum RackWidth: Int, Codable, CaseIterable, Identifiable, Sendable {
    case full = 6
    case half = 3
    case third = 2

    /// Number of horizontal grid columns across a rack.
    public static let gridColumns = 12

    public var id: Int { rawValue }
    /// Width in twelfths of the rack.
    public var columns: Int { rawValue * 2 }
    public var fraction: Double { Double(columns) / Double(Self.gridColumns) }

    public var label: String {
        switch self {
        case .full: return "Full width (19\")"
        case .half: return "Half rack"
        case .third: return "Third rack"
        }
    }

    public var shortLabel: String {
        switch self {
        case .full: return "Full"
        case .half: return "1/2"
        case .third: return "1/3"
        }
    }

    /// Allowed starting columns, left to right: left, center, right.
    public var positions: [Int] {
        switch self {
        case .full: return [0]
        case .half: return [0, 3, 6]
        case .third: return [0, 4, 8]
        }
    }

    /// The centered position.
    public var centerColumn: Int { (Self.gridColumns - columns) / 2 }

    /// Snaps an arbitrary start column to the nearest allowed position.
    public func snap(column: Int) -> Int {
        positions.min { abs($0 - column) < abs($1 - column) } ?? 0
    }

    public func positionName(column: Int) -> String {
        guard self != .full else { return "" }
        switch snap(column: column) {
        case 0: return "Left"
        case centerColumn: return "Center"
        default: return "Right"
        }
    }
}

// MARK: - Port

public struct GearPort: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: PortKind
    public var direction: PortDirection
    public var face: RackFace

    public init(id: UUID = UUID(), name: String, kind: PortKind = .xlr,
                direction: PortDirection = .input, face: RackFace = .rear) {
        self.id = id
        self.name = name
        self.kind = kind
        self.direction = direction
        self.face = face
    }

    enum CodingKeys: String, CodingKey { case id, name, kind, direction, face }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        name = c.decode(.name, default: "Port")
        kind = c.decode(.kind, default: PortKind.other)
        direction = c.decode(.direction, default: PortDirection.bidirectional)
        face = c.decode(.face, default: RackFace.rear)
    }

    /// Generates a numbered run of ports, e.g. "Input 1" … "Input 16".
    public static func series(base: String, start: Int = 1, count: Int, kind: PortKind,
                              direction: PortDirection, face: RackFace) -> [GearPort] {
        guard count > 0 else { return [] }
        return (0..<count).map { i in
            GearPort(name: "\(base) \(start + i)", kind: kind, direction: direction, face: face)
        }
    }
}

// MARK: - Gear

public struct GearItem: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var manufacturer: String
    public var model: String
    public var category: GearCategory
    public var rackUnits: Int
    public var depthInches: Double?
    public var weightLbs: Double?
    public var powerWatts: Double?
    /// Optional explicit heat output; otherwise derived from watts.
    public var heatBTU: Double?
    public var price: Double?
    public var productURL: String
    public var notes: String
    public var frontImage: Data?
    public var rearImage: Data?
    public var ports: [GearPort]
    public var tintHex: String
    public var width: RackWidth
    /// Shelves and trays: other gear can sit inside their rack space.
    public var holdsGear: Bool

    public init(id: UUID = UUID(), manufacturer: String = "", model: String = "",
                category: GearCategory = .other, rackUnits: Int = 1,
                depthInches: Double? = nil, weightLbs: Double? = nil, powerWatts: Double? = nil,
                heatBTU: Double? = nil, price: Double? = nil, productURL: String = "",
                notes: String = "", frontImage: Data? = nil, rearImage: Data? = nil,
                ports: [GearPort] = [], tintHex: String? = nil, width: RackWidth = .full,
                holdsGear: Bool = false) {
        self.id = id
        self.manufacturer = manufacturer
        self.model = model
        self.category = category
        self.rackUnits = max(1, rackUnits)
        self.depthInches = depthInches
        self.weightLbs = weightLbs
        self.powerWatts = powerWatts
        self.heatBTU = heatBTU
        self.price = price
        self.productURL = productURL
        self.notes = notes
        self.frontImage = frontImage
        self.rearImage = rearImage
        self.ports = ports
        self.tintHex = tintHex ?? category.defaultTint
        self.width = width
        self.holdsGear = holdsGear
    }

    enum CodingKeys: String, CodingKey {
        case id, manufacturer, model, category, rackUnits, depthInches, weightLbs, powerWatts
        case heatBTU, price, productURL, notes, frontImage, rearImage, ports, tintHex, width, holdsGear
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        manufacturer = c.decode(.manufacturer, default: "")
        model = c.decode(.model, default: "")
        category = c.decode(.category, default: GearCategory.other)
        rackUnits = max(1, c.decode(.rackUnits, default: 1))
        depthInches = try c.decodeIfPresent(Double.self, forKey: .depthInches)
        weightLbs = try c.decodeIfPresent(Double.self, forKey: .weightLbs)
        powerWatts = try c.decodeIfPresent(Double.self, forKey: .powerWatts)
        heatBTU = try c.decodeIfPresent(Double.self, forKey: .heatBTU)
        price = try c.decodeIfPresent(Double.self, forKey: .price)
        productURL = c.decode(.productURL, default: "")
        notes = c.decode(.notes, default: "")
        frontImage = try c.decodeIfPresent(Data.self, forKey: .frontImage)
        rearImage = try c.decodeIfPresent(Data.self, forKey: .rearImage)
        ports = c.decodeLossy(.ports)
        tintHex = c.decode(.tintHex, default: category.defaultTint)
        width = c.decode(.width, default: RackWidth.full)
        // Older libraries: treat existing shelves as gear-holding.
        holdsGear = c.decode(.holdsGear,
                             default: category == .accessory && model.localizedCaseInsensitiveContains("shelf"))
    }

    public var displayName: String {
        let parts = [manufacturer, model].map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? "Untitled Gear" : parts.joined(separator: " ")
    }

    /// Heat load in BTU/hr (1 W ≈ 3.412 BTU/hr).
    public var effectiveBTU: Double? {
        if let heatBTU { return heatBTU }
        if let powerWatts { return powerWatts * 3.412 }
        return nil
    }

    public func image(for face: RackFace) -> Data? { face == .front ? frontImage : rearImage }

    public func port(id: UUID?) -> GearPort? {
        guard let id else { return nil }
        return ports.first { $0.id == id }
    }
}

// MARK: - Rack

public struct Placement: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var gearID: UUID
    /// Lowest rack unit occupied, numbered from the bottom starting at 1.
    public var bottomU: Int
    /// Which rails the device is mounted to.
    public var face: RackFace
    /// Custom name, e.g. "FOH Stage Box A". Empty = use gear name.
    public var label: String
    /// Power circuit / PDU feed, e.g. "A", "B", "UPS".
    public var circuit: String
    /// Horizontal start in twelfths of the rack width, measured from the
    /// front-left (0 = left edge).
    public var column: Int
    public var notes: String

    public init(id: UUID = UUID(), gearID: UUID, bottomU: Int, face: RackFace = .front,
                label: String = "", circuit: String = "A", notes: String = "", column: Int = 0) {
        self.id = id
        self.gearID = gearID
        self.bottomU = bottomU
        self.face = face
        self.label = label
        self.circuit = circuit
        self.column = column
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey { case id, gearID, bottomU, face, label, circuit, notes, column12, column }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(gearID, forKey: .gearID)
        try c.encode(bottomU, forKey: .bottomU)
        try c.encode(face, forKey: .face)
        try c.encode(label, forKey: .label)
        try c.encode(circuit, forKey: .circuit)
        try c.encode(notes, forKey: .notes)
        try c.encode(column, forKey: .column12)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        gearID = try c.decode(UUID.self, forKey: .gearID)
        bottomU = c.decode(.bottomU, default: 1)
        face = c.decode(.face, default: RackFace.front)
        label = c.decode(.label, default: "")
        circuit = c.decode(.circuit, default: "A")
        // "column" was in sixths in earlier versions; "column12" is twelfths.
        if let twelfths = try c.decodeIfPresent(Int.self, forKey: .column12) {
            column = twelfths
        } else {
            column = c.decode(.column, default: 0) * 2
        }
        notes = c.decode(.notes, default: "")
    }
}

public struct Rack: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var location: String
    public var units: Int
    /// Usable rail-to-rail depth.
    public var depthInches: Double
    /// Some racks label U1 at the top instead of the bottom.
    public var numberFromTop: Bool
    public var voltage: Double
    /// Breaker rating of each circuit feeding this rack.
    public var breakerAmps: Double
    public var placements: [Placement]
    public var notes: String

    public init(id: UUID = UUID(), name: String = "Rack", location: String = "",
                units: Int = 12, depthInches: Double = 24, numberFromTop: Bool = false,
                voltage: Double = 120, breakerAmps: Double = 20,
                placements: [Placement] = [], notes: String = "") {
        self.id = id
        self.name = name
        self.location = location
        self.units = max(1, units)
        self.depthInches = depthInches
        self.numberFromTop = numberFromTop
        self.voltage = voltage
        self.breakerAmps = breakerAmps
        self.placements = placements
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case id, name, location, units, depthInches, numberFromTop, voltage, breakerAmps, placements, notes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        name = c.decode(.name, default: "Rack")
        location = c.decode(.location, default: "")
        units = max(1, c.decode(.units, default: 12))
        depthInches = c.decode(.depthInches, default: 24.0)
        numberFromTop = c.decode(.numberFromTop, default: false)
        voltage = c.decode(.voltage, default: 120.0)
        breakerAmps = c.decode(.breakerAmps, default: 20.0)
        placements = c.decodeLossy(.placements)
        notes = c.decode(.notes, default: "")
    }

    /// The number printed on the rail for an internal (bottom-based) U index.
    public func displayNumber(forU u: Int) -> Int { numberFromTop ? units - u + 1 : u }
}

// MARK: - Cables

public struct CableEnd: Codable, Hashable, Sendable {
    /// nil = off-rack endpoint (stage pocket, projector, wall plate…).
    public var placementID: UUID?
    public var portID: UUID?
    public var externalName: String

    public init(placementID: UUID? = nil, portID: UUID? = nil, externalName: String = "") {
        self.placementID = placementID
        self.portID = portID
        self.externalName = externalName
    }

    public static func external(_ name: String) -> CableEnd { CableEnd(externalName: name) }
    public var isExternal: Bool { placementID == nil }
}

public struct Cable: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var label: String
    public var type: CableType
    public var from: CableEnd
    public var to: CableEnd
    public var lengthFeet: Double?
    public var color: CableColor
    public var notes: String

    public init(id: UUID = UUID(), label: String = "", type: CableType = .other,
                from: CableEnd = CableEnd(), to: CableEnd = CableEnd(),
                lengthFeet: Double? = nil, color: CableColor = .black, notes: String = "") {
        self.id = id
        self.label = label
        self.type = type
        self.from = from
        self.to = to
        self.lengthFeet = lengthFeet
        self.color = color
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey { case id, label, type, from, to, lengthFeet, color, notes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        label = c.decode(.label, default: "")
        type = c.decode(.type, default: CableType.other)
        from = c.decode(.from, default: CableEnd())
        to = c.decode(.to, default: CableEnd())
        lengthFeet = try c.decodeIfPresent(Double.self, forKey: .lengthFeet)
        color = c.decode(.color, default: CableColor.black)
        notes = c.decode(.notes, default: "")
    }

    public func touches(placementID: UUID) -> Bool {
        from.placementID == placementID || to.placementID == placementID
    }
}

// MARK: - Project

public struct Project: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var venue: String
    public var notes: String
    public var racks: [Rack]
    /// Snapshot of every gear item used in this project, so a project file
    /// is self-contained and can be shared without the library.
    public var gear: [GearItem]
    public var cables: [Cable]
    public var cableLabelPrefix: String
    public var nextCableNumber: Int
    public var formatVersion: Int

    public init(id: UUID = UUID(), name: String = "Untitled Project", venue: String = "",
                notes: String = "", racks: [Rack] = [], gear: [GearItem] = [],
                cables: [Cable] = [], cableLabelPrefix: String = "C", nextCableNumber: Int = 1) {
        self.id = id
        self.name = name
        self.venue = venue
        self.notes = notes
        self.racks = racks
        self.gear = gear
        self.cables = cables
        self.cableLabelPrefix = cableLabelPrefix
        self.nextCableNumber = nextCableNumber
        self.formatVersion = 1
    }

    enum CodingKeys: String, CodingKey {
        case id, name, venue, notes, racks, gear, cables, cableLabelPrefix, nextCableNumber, formatVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.decode(.id, default: UUID())
        name = c.decode(.name, default: "Untitled Project")
        venue = c.decode(.venue, default: "")
        notes = c.decode(.notes, default: "")
        racks = c.decodeLossy(.racks)
        gear = c.decodeLossy(.gear)
        cables = c.decodeLossy(.cables)
        cableLabelPrefix = c.decode(.cableLabelPrefix, default: "C")
        nextCableNumber = c.decode(.nextCableNumber, default: 1)
        formatVersion = c.decode(.formatVersion, default: 1)
    }

    public static func newDefault() -> Project {
        Project(name: "New Church AV Project",
                racks: [Rack(name: "FOH Rack", location: "Front of House", units: 12),
                        Rack(name: "Stage Rack", location: "Stage Left", units: 16)])
    }

    // MARK: Lookup

    public func gear(id: UUID) -> GearItem? { gear.first { $0.id == id } }

    public struct PlacementLocation: Hashable, Sendable {
        public var rackIndex: Int
        public var placementIndex: Int
    }

    public func locate(placementID: UUID) -> PlacementLocation? {
        for (ri, rack) in racks.enumerated() {
            if let pi = rack.placements.firstIndex(where: { $0.id == placementID }) {
                return PlacementLocation(rackIndex: ri, placementIndex: pi)
            }
        }
        return nil
    }

    public func placement(id: UUID) -> Placement? {
        guard let loc = locate(placementID: id) else { return nil }
        return racks[loc.rackIndex].placements[loc.placementIndex]
    }

    public func rack(containing placementID: UUID) -> Rack? {
        guard let loc = locate(placementID: placementID) else { return nil }
        return racks[loc.rackIndex]
    }

    public func rackIndex(id: UUID) -> Int? { racks.firstIndex { $0.id == id } }

    public func displayName(of placement: Placement) -> String {
        let trimmed = placement.label.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        return gear(id: placement.gearID)?.displayName ?? "Missing Gear"
    }

    /// e.g. "FOH Rack › Allen & Heath DM32 › Input 1"
    public func describe(_ end: CableEnd) -> String {
        guard let pid = end.placementID else {
            let n = end.externalName.trimmingCharacters(in: .whitespaces)
            return n.isEmpty ? "—" : n
        }
        guard let rack = rack(containing: pid), let p = placement(id: pid) else { return "Missing device" }
        var parts = [rack.name, displayName(of: p)]
        if let port = gear(id: p.gearID)?.port(id: end.portID) { parts.append(port.name) }
        return parts.joined(separator: " › ")
    }

    public func cables(attachedTo placementID: UUID) -> [Cable] {
        cables.filter { $0.touches(placementID: placementID) }
    }

    public func cable(attachedTo placementID: UUID, portID: UUID) -> Cable? {
        cables.first {
            ($0.from.placementID == placementID && $0.from.portID == portID) ||
            ($0.to.placementID == placementID && $0.to.portID == portID)
        }
    }

    public var allPlacements: [Placement] { racks.flatMap { $0.placements } }

    // MARK: Mutation helpers

    public mutating func makeCableLabel() -> String {
        let label = "\(cableLabelPrefix)-" + String(format: "%03d", nextCableNumber)
        nextCableNumber += 1
        return label
    }

    /// Re-labels every cable sequentially in its current list order.
    public mutating func renumberCables() {
        nextCableNumber = 1
        for i in cables.indices {
            cables[i].label = makeCableLabel()
        }
    }

    public mutating func removePlacement(id: UUID) {
        guard let loc = locate(placementID: id) else { return }
        racks[loc.rackIndex].placements.remove(at: loc.placementIndex)
        cables.removeAll { $0.touches(placementID: id) }
        pruneUnusedGear()
    }

    public mutating func removeRack(id: UUID) {
        guard let idx = rackIndex(id: id) else { return }
        let ids = racks[idx].placements.map(\.id)
        racks.remove(at: idx)
        cables.removeAll { cable in ids.contains { cable.touches(placementID: $0) } }
        pruneUnusedGear()
    }

    /// Drops gear snapshots no placement uses anymore.
    public mutating func pruneUnusedGear() {
        let used = Set(allPlacements.map(\.gearID))
        gear.removeAll { !used.contains($0.id) }
    }

    /// Ensures a gear snapshot exists in the project (keeps the existing copy if present).
    public mutating func adopt(_ item: GearItem) {
        if gear(id: item.id) == nil { gear.append(item) }
    }

    public mutating func replaceGear(_ item: GearItem) {
        if let i = gear.firstIndex(where: { $0.id == item.id }) { gear[i] = item }
    }
}

/// File wrapper for exporting/importing a shared gear library.
public struct LibraryFile: Codable, Sendable {
    public var formatVersion: Int
    public var items: [GearItem]
    public init(items: [GearItem]) {
        self.formatVersion = 1
        self.items = items
    }
}
