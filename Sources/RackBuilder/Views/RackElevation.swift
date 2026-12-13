import SwiftUI
import RackCore

/// Callbacks for the interactive editor. `nil` renders a static drawing (exports).
struct RackInteraction {
    var onSelectPlacement: (UUID) -> Void
    var onSelectRack: () -> Void
    /// payload, U under the cursor, column (twelfths, from the front) under the cursor, rack face → accepted?
    var onDrop: (String, Int, Int, RackFace) -> Bool
    var onEditGear: (UUID) -> Void
    var onRemove: (UUID) -> Void
    var onDuplicate: (UUID) -> Void
    var onFlip: (UUID) -> Void
    /// placement, new start column (Left / Center / Right for narrow gear)
    var onSetColumn: (UUID, Int) -> Void
    var onNewCable: (UUID) -> Void
}

/// Scale drawing of one rack face. 1U = 1.75", rack width = 19".
struct RackElevation: View {
    let rack: Rack
    let project: Project
    let face: RackFace
    /// Points per inch.
    let scale: CGFloat
    var selectedPlacementID: UUID? = nil
    var highlighted: Set<UUID> = []
    var isSelectedRack = false
    var summary: PowerSummary? = nil
    var interaction: RackInteraction? = nil

    @State private var isTargeted = false

    private var uH: CGFloat { 1.75 * scale }
    private var innerW: CGFloat { 19 * scale }
    private var postW: CGFloat { max(22, 1.1 * scale) }
    private var bodyH: CGFloat { CGFloat(rack.units) * uH }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            HStack(spacing: 0) {
                railNumbers
                slots
                railNumbers
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.13)))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isTargeted ? Color.green : (isSelectedRack ? Color.accentColor : Color.clear),
                            lineWidth: 3)
            )
            HStack {
                feet
                Spacer()
                feet
            }
            .padding(.horizontal, 10)
            .frame(width: innerW + postW * 2 + 12)
        }
        .fixedSize()
    }

    // MARK: Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(rack.name).font(.headline)
                Text("\(rack.units)U · \(face.rawValue)").font(.subheadline).foregroundStyle(.secondary)
            }
            if !rack.location.isEmpty {
                Text(rack.location).font(.caption).foregroundStyle(.secondary)
            }
            if let s = summary {
                HStack(spacing: 10) {
                    Label("\(Fmt.num(s.totalWatts)) W", systemImage: "bolt.fill")
                    Text("\(Fmt.num(s.totalAmps, digits: 1)) A")
                    Text("\(s.usedUnits)/\(s.totalUnits)U used")
                    if s.weightLbs > 0 { Text("\(Fmt.num(s.weightLbs)) lb") }
                }
                .font(.caption)
                .foregroundStyle(statusColor(s.status))
            }
        }
        .frame(width: innerW + postW * 2 + 12, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { interaction?.onSelectRack() }
    }

    private func statusColor(_ status: LoadStatus) -> Color {
        switch status {
        case .ok: return .secondary
        case .warning: return .orange
        case .over: return .red
        }
    }

    private var railNumbers: some View {
        VStack(spacing: 0) {
            ForEach(0..<rack.units, id: \.self) { i in
                let u = rack.units - i
                Text("\(rack.displayNumber(forU: u))")
                    .font(.system(size: max(8, min(uH * 0.3, 14)), design: .monospaced))
                    .foregroundStyle(Color(white: 0.7))
                    .frame(width: postW, height: uH)
            }
        }
        .background(Color(white: 0.22))
    }

    private var slots: some View {
        ZStack(alignment: .topLeading) {
            // Plain shapes rather than Canvas: ImageRenderer (PDF/PNG export) can't draw
            // Canvas and puts a yellow "unsupported view" placeholder in its place.
            RackGridLines(units: rack.units)
                .stroke(Color(white: 0.28), lineWidth: 1)
                .frame(width: innerW, height: bodyH)
            RailHoles(units: rack.units, inset: scale * 0.35, radius: max(1.5, scale * 0.09))
                .fill(Color(white: 0.05))
                .frame(width: innerW, height: bodyH)

            // Devices on the opposite rails are seen from behind; draw them first,
            // then shelves, then whatever sits on them.
            ForEach(rack.placements.filter { $0.face != face }) { p in
                tile(p, facing: false)
            }
            ForEach(rack.placements.filter { $0.face == face && holdsGear($0) }) { p in
                tile(p, facing: true)
            }
            ForEach(rack.placements.filter { $0.face == face && !holdsGear($0) }) { p in
                tile(p, facing: true)
            }
        }
        .frame(width: innerW, height: bodyH, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { interaction?.onSelectRack() }
        .modifier(RackDropTarget(enabled: interaction != nil, isTargeted: $isTargeted) { payload, location in
            guard let interaction else { return false }
            let row = max(0, min(rack.units - 1, Int(location.y / uH)))
            let grid = RackWidth.gridColumns
            let seen = max(0, min(grid - 1, Int(location.x / (innerW / CGFloat(grid)))))
            let column = face == .front ? seen : grid - 1 - seen
            return interaction.onDrop(payload, rack.units - row, column, face)
        })
    }

    private var feet: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color(white: 0.25))
            .frame(width: max(20, scale * 1.5), height: max(5, scale * 0.3))
    }

    private func holdsGear(_ p: Placement) -> Bool {
        project.gear(id: p.gearID)?.holdsGear ?? false
    }

    // MARK: Device tile

    @ViewBuilder
    private func tile(_ p: Placement, facing: Bool) -> some View {
        if let g = project.gear(id: p.gearID) {
            let top = p.bottomU + g.rackUnits - 1
            let y = CGFloat(rack.units - top) * uH
            let h = CGFloat(g.rackUnits) * uH
            let w = innerW * CGFloat(g.width.fraction)
            // Columns are measured from the front-left; the rear view is mirrored.
            let col = g.width.snap(column: p.column)
            let grid = RackWidth.gridColumns
            let x = innerW * CGFloat(face == .front ? col : grid - col - g.width.columns) / CGFloat(grid)
            let isSelected = p.id == selectedPlacementID
            let isLinked = highlighted.contains(p.id)
            let name = project.displayName(of: p)
            let topLabel = "U\(rack.displayNumber(forU: top))"
            let span = g.rackUnits > 1 ? "\(topLabel)–U\(rack.displayNumber(forU: p.bottomU))" : topLabel
            let side = g.width == .full ? "" : " \(g.width.positionName(column: col).lowercased()) \(g.width.shortLabel)"
            let tip = "\(name) — \(span)\(side) · \(p.face.rawValue) rails · Circuit \(p.circuit)"

            GearFaceView(gear: g, label: name, showingRear: !facing, scale: scale)
                .frame(width: w, height: h)
                .overlay(
                    Rectangle()
                        .stroke(isSelected ? Color.accentColor : (isLinked ? Color.orange : Color.clear),
                                lineWidth: isSelected ? 3 : 2)
                )
                .overlay(alignment: .topTrailing) {
                    if !facing && g.rearImage == nil {
                        Text("REAR")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 3)
                            .background(Color.black.opacity(0.6))
                            .foregroundStyle(.white)
                            .padding(3)
                    }
                }
                .offset(x: x, y: y)
                .help(tip)
                .onTapGesture { interaction?.onSelectPlacement(p.id) }
                .draggable(DragPayload.placement(p.id)) {
                    GearFaceView(gear: g, label: name, showingRear: !facing, scale: 10)
                        .frame(width: 190 * CGFloat(g.width.fraction), height: 17.5 * CGFloat(g.rackUnits))
                }
                .contextMenu {
                    if let i = interaction {
                        Button("Edit Gear…") { i.onEditGear(p.id) }
                        Button("New Cable From Here…") { i.onNewCable(p.id) }
                        Divider()
                        Button("Duplicate") { i.onDuplicate(p.id) }
                        Button("Move to \(p.face.opposite.rawValue) Rails") { i.onFlip(p.id) }
                        if g.width != .full {
                            Menu("Position") {
                                ForEach(g.width.positions, id: \.self) { c in
                                    Button(g.width.positionName(column: c)) { i.onSetColumn(p.id, c) }
                                        .disabled(c == col)
                                }
                            }
                        }
                        Divider()
                        Button("Remove From Rack", role: .destructive) { i.onRemove(p.id) }
                    }
                }
        }
    }
}

/// A device's front or rear panel: the photo if there is one, otherwise a drawn faceplate.
struct GearFaceView: View {
    let gear: GearItem
    var label: String = ""
    var showingRear = false
    let scale: CGFloat

    var body: some View {
        let data = showingRear ? gear.rearImage : gear.frontImage
        if let img = ImageCache.image(data, key: "\(gear.id)-\(showingRear ? "r" : "f")") {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .overlay(alignment: .bottomLeading) {
                    if !label.isEmpty && label != gear.displayName && scale >= 14 {
                        Text(label)
                            .font(.system(size: max(8, min(scale * 0.45, 12)), weight: .semibold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.black.opacity(0.65)))
                            .foregroundStyle(.white)
                            .padding(.leading, scale * 1.2)
                            .padding(.bottom, 2)
                    }
                }
        } else {
            PlaceholderFaceplate(
                title: label.isEmpty ? gear.displayName : label,
                subtitle: label.isEmpty || label == gear.displayName
                    ? "\(gear.rackUnits)U · \(gear.category.rawValue)" : gear.displayName,
                tint: Color(hex: gear.tintHex),
                scale: scale,
                units: gear.rackUnits,
                showingRear: showingRear,
                showEars: gear.width == .full)
        }
    }
}

struct PlaceholderFaceplate: View {
    let title: String
    let subtitle: String
    let tint: Color
    let scale: CGFloat
    let units: Int
    var showingRear = false
    var showEars = true

    private var uH: CGFloat { 1.75 * scale }

    var body: some View {
        ZStack {
            Rectangle().fill(
                LinearGradient(colors: [tint.opacity(showingRear ? 0.6 : 1), tint.opacity(showingRear ? 0.45 : 0.8)],
                               startPoint: .top, endPoint: .bottom))
            if showEars {
                HStack {
                    ear
                    Spacer()
                    ear
                }
            }
            VStack(spacing: 2) {
                Text(title)
                    .font(.system(size: max(8, min(uH * 0.3, 18)), weight: .semibold))
                if units > 1 || scale >= 18 {
                    Text(subtitle)
                        .font(.system(size: max(7, min(uH * 0.2, 12))))
                        .opacity(0.75)
                }
            }
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, showEars ? scale * 1.3 : 3)
        }
        .overlay(Rectangle().stroke(Color.black.opacity(0.6), lineWidth: 1))
    }

    private var ear: some View {
        VStack(spacing: 0) {
            ForEach(0..<units, id: \.self) { _ in
                Circle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: scale * 0.28, height: scale * 0.28)
                    .frame(height: uH)
            }
        }
        .frame(width: scale * 0.75)
    }
}

/// Horizontal lines between rack units.
struct RackGridLines: Shape {
    let units: Int

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard units > 0 else { return path }
        let uH = rect.height / CGFloat(units)
        for i in 0...units {
            let y = rect.minY + CGFloat(i) * uH
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

/// Three mounting holes per U down each rail.
struct RailHoles: Shape {
    let units: Int
    let inset: CGFloat
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard units > 0 else { return path }
        let step = rect.height / CGFloat(units * 3)
        for i in 0..<(units * 3) {
            let y = rect.minY + (CGFloat(i) + 0.5) * step
            for x in [rect.minX + inset, rect.maxX - inset] {
                path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
        }
        return path
    }
}

/// Drop handling for the editor only; exported drawings skip it entirely so
/// ImageRenderer never sees an AppKit-backed modifier.
struct RackDropTarget: ViewModifier {
    let enabled: Bool
    @Binding var isTargeted: Bool
    let onDrop: (String, CGPoint) -> Bool

    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: String.self) { items, location in
                guard let payload = items.first else { return false }
                return onDrop(payload, location)
            } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
