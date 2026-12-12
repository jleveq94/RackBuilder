import SwiftUI
import RackCore

struct InspectorView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if let p = state.selectedPlacement, let rack = state.project.rack(containing: p.id),
           let g = state.gear(id: p.gearID) {
            PlacementInspector(placement: p, rack: rack, gear: g)
                .id(p.id)
        } else if let rack = state.selectedRack {
            RackInspector(rack: rack)
                .id(rack.id)
        } else {
            ProjectInspector()
        }
    }
}

// MARK: - Device

struct PlacementInspector: View {
    @Environment(AppState.self) private var state
    let placement: Placement
    let rack: Rack
    let gear: GearItem

    var body: some View {
        let top = placement.bottomU + gear.rackUnits - 1
        Form {
            Section {
                GearFaceView(gear: gear, label: state.project.displayName(of: placement),
                             showingRear: state.viewFace != placement.face, scale: 13)
                    .frame(width: 247 * CGFloat(gear.width.fraction), height: 22.75 * CGFloat(gear.rackUnits))
                    .frame(maxWidth: .infinity)
                Text(gear.displayName).font(.headline)
                TextField("Label", text: state.placementBinding(placement, \.label, "Rename Device"),
                          prompt: Text(gear.displayName))
                LabeledContent("Rack", value: rack.name)
                LabeledContent("Position") {
                    HStack {
                        Text(gear.rackUnits > 1
                             ? "U\(rack.displayNumber(forU: top))–U\(rack.displayNumber(forU: placement.bottomU))"
                             : "U\(rack.displayNumber(forU: top))")
                        if gear.width != .full {
                            Text("· \(gear.width.positionName(column: placement.column)) \(gear.width.shortLabel)")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if gear.width != .full {
                            Button { state.nudgeSideways(placement.id, by: -1) } label: { Image(systemName: "chevron.left") }
                                .help("Slide left (as seen from the front)")
                            Button { state.nudgeSideways(placement.id, by: 1) } label: { Image(systemName: "chevron.right") }
                                .help("Slide right (as seen from the front)")
                        }
                        Button { state.nudge(placement.id, by: 1) } label: { Image(systemName: "chevron.up") }
                        Button { state.nudge(placement.id, by: -1) } label: { Image(systemName: "chevron.down") }
                    }
                    .buttonStyle(.borderless)
                }
                if gear.width != .full {
                    Picker("Side to side", selection: Binding(
                        get: { gear.width.snap(column: placement.column) },
                        set: { state.setColumn(placement.id, $0) })) {
                        ForEach(gear.width.positions, id: \.self) { c in
                            Text(gear.width.positionName(column: c)).tag(c)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Mounted on", selection: Binding(
                    get: { placement.face },
                    set: { f in if f != placement.face { state.flipFace(placement.id) } })) {
                    ForEach(RackFace.allCases) { f in Text("\(f.rawValue) rails").tag(f) }
                }
                TextField("Power circuit", text: state.placementBinding(placement, \.circuit, "Change Circuit"),
                          prompt: Text("A"))
                HStack {
                    Button("Edit Gear…") { state.editProjectGear(for: placement.id) }
                    Spacer()
                    Button("Remove", role: .destructive) { state.removePlacement(placement.id) }
                }
            }

            Section("Specs") {
                LabeledContent("Category", value: gear.category.rawValue)
                LabeledContent("Height", value: "\(gear.rackUnits)U")
                LabeledContent("Width", value: gear.width.label)
                LabeledContent("Power", value: Fmt.num(gear.powerWatts, suffix: " W"))
                LabeledContent("Current", value: Fmt.num(gear.powerWatts.map { $0 / max(rack.voltage, 1) },
                                                          digits: 2, suffix: " A @ \(Fmt.num(rack.voltage)) V"))
                LabeledContent("Heat", value: Fmt.num(gear.effectiveBTU, suffix: " BTU/hr"))
                LabeledContent("Weight", value: Fmt.num(gear.weightLbs, digits: 1, suffix: " lb"))
                LabeledContent("Depth", value: Fmt.num(gear.depthInches, digits: 1, suffix: "\""))
                LabeledContent("Price", value: Fmt.money(gear.price))
                if let url = URL(string: gear.productURL), !gear.productURL.isEmpty {
                    Link("Product page", destination: url)
                }
            }

            Section {
                if gear.ports.isEmpty {
                    Text("No ports defined. Edit the gear to add inputs, outputs and power.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(gear.ports) { port in
                    PortRow(port: port, placement: placement)
                }
                Button("New Cable From This Device…") { state.newCable(from: placement.id) }
            } header: {
                Text("Ports & Connections")
            } footer: {
                let n = state.project.cables(attachedTo: placement.id).count
                Text("\(n) cable\(n == 1 ? "" : "s") connected. Connected devices are outlined in orange.")
            }

            Section("Notes") {
                TextField("Notes", text: state.placementBinding(placement, \.notes, "Edit Notes"), axis: .vertical)
                    .lineLimit(3...8)
            }
        }
        .formStyle(.grouped)
    }
}

struct PortRow: View {
    @Environment(AppState.self) private var state
    let port: GearPort
    let placement: Placement

    var body: some View {
        let cable = state.project.cable(attachedTo: placement.id, portID: port.id)
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(port.kind.isPower ? Color.yellow : Color.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 0) {
                Text(port.name)
                Text("\(port.kind.rawValue) · \(port.face.rawValue)")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let cable {
                Button {
                    state.editCable(cable.id)
                } label: {
                    Text("\(cable.label) → \(otherEnd(cable))")
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.borderless)
                .help(state.project.describe(cable.from) + "  →  " + state.project.describe(cable.to))
            } else {
                Button("Connect") { state.newCable(from: placement.id, port: port) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
        }
    }

    private var icon: String {
        switch port.direction {
        case .input: return "arrow.down.to.line"
        case .output: return "arrow.up.to.line"
        case .bidirectional: return "arrow.up.arrow.down"
        }
    }

    private func otherEnd(_ cable: Cable) -> String {
        let end = cable.from.placementID == placement.id && cable.from.portID == port.id ? cable.to : cable.from
        if let pid = end.placementID, let p = state.project.placement(id: pid) {
            return state.project.displayName(of: p)
        }
        return end.externalName.isEmpty ? "—" : end.externalName
    }
}

// MARK: - Rack

struct RackInspector: View {
    @Environment(AppState.self) private var state
    let rack: Rack

    var body: some View {
        let s = PowerCalculator.summarize(rack: rack, project: state.project)
        Form {
            Section("Rack") {
                TextField("Name", text: state.rackBinding(rack, \.name, "Rename Rack"))
                TextField("Location", text: state.rackBinding(rack, \.location, "Change Location"),
                          prompt: Text("e.g. FOH, Stage Left, Booth"))
                Stepper(value: Binding(get: { rack.units }, set: { state.setRackUnits(rack, $0) }), in: 1...60) {
                    LabeledContent("Height", value: "\(rack.units)U")
                }
                TextField("Rail depth (in)", value: state.rackBinding(rack, \.depthInches, "Change Depth"),
                          format: .number)
                Toggle("Number U from the top", isOn: state.rackBinding(rack, \.numberFromTop, "Change Numbering"))
            }
            Section("Power Feed") {
                Picker("Voltage", selection: state.rackBinding(rack, \.voltage, "Change Voltage")) {
                    Text("120 V").tag(120.0)
                    Text("208 V").tag(208.0)
                    Text("230 V").tag(230.0)
                    Text("240 V").tag(240.0)
                }
                Picker("Breaker per circuit", selection: state.rackBinding(rack, \.breakerAmps, "Change Breaker")) {
                    Text("15 A").tag(15.0)
                    Text("20 A").tag(20.0)
                    Text("30 A").tag(30.0)
                    Text("16 A").tag(16.0)
                    Text("32 A").tag(32.0)
                }
                PowerMeter(summary: s)
            }
            Section("Summary") {
                LabeledContent("Devices", value: "\(rack.placements.count)")
                LabeledContent("Space", value: "\(s.usedUnits)U used · \(s.freeUnits)U free")
                LabeledContent("Heat", value: Fmt.num(s.btuPerHour, suffix: " BTU/hr"))
                LabeledContent("Weight", value: Fmt.num(s.weightLbs, suffix: " lb") +
                               (s.missingWeight.isEmpty ? "" : " + \(s.missingWeight.count) unknown"))
                LabeledContent("Gear cost", value: Fmt.money(s.totalPrice))
            }
            Section("Notes") {
                TextField("Notes", text: state.rackBinding(rack, \.notes, "Edit Notes"), axis: .vertical)
                    .lineLimit(3...8)
            }
            Section {
                Button("Fill Empty Space With Blanks") { state.fillWithBlanks(rack.id) }
                Button("Duplicate Rack") { state.duplicateRack(rack.id) }
                Button("Delete Rack", role: .destructive) { state.deleteRack(rack.id) }
            }
        }
        .formStyle(.grouped)
    }
}

struct PowerMeter: View {
    let summary: PowerSummary

    var body: some View {
        if summary.circuits.isEmpty {
            Text("No powered devices yet.").font(.callout).foregroundStyle(.secondary)
        }
        ForEach(summary.circuits) { c in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Circuit \(c.name)").fontWeight(.medium)
                    Spacer()
                    Text("\(Fmt.num(c.watts)) W · \(Fmt.num(c.amps, digits: 1)) / \(Fmt.num(c.breakerAmps)) A")
                        .monospacedDigit()
                }
                ProgressView(value: min(c.fraction, 1))
                    .tint(color(c.status))
                if c.status != .ok {
                    Text(c.status == .over ? "Exceeds the breaker — split this load." :
                            "Above 80% — not recommended for continuous loads.")
                        .font(.caption).foregroundStyle(color(c.status))
                }
            }
        }
        if !summary.missingPower.isEmpty {
            Text("No power figure for: \(summary.missingPower.joined(separator: ", "))")
                .font(.caption).foregroundStyle(.orange)
        }
    }

    private func color(_ s: LoadStatus) -> Color {
        switch s {
        case .ok: return .green
        case .warning: return .orange
        case .over: return .red
        }
    }
}

// MARK: - Project

struct ProjectInspector: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Form {
            Section("Project") {
                TextField("Name", text: state.projectBinding(\.name, "Rename Project"))
                TextField("Church / venue", text: state.projectBinding(\.venue, "Change Venue"))
                TextField("Cable label prefix", text: state.projectBinding(\.cableLabelPrefix, "Change Prefix"))
            }
            Section("Totals") {
                LabeledContent("Racks", value: "\(state.project.racks.count)")
                LabeledContent("Devices", value: "\(state.project.allPlacements.count)")
                LabeledContent("Cables", value: "\(state.project.cables.count)")
                LabeledContent("Gear cost", value: Fmt.money(Reports.totalPrice(state.project)))
            }
            Section("Notes") {
                TextField("Notes", text: state.projectBinding(\.notes, "Edit Notes"), axis: .vertical)
                    .lineLimit(4...12)
            }
            Section {
                Text("Select a rack or device to see its details.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
