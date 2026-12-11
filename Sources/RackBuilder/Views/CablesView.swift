import SwiftUI
import RackCore

struct CablesView: View {
    @Environment(AppState.self) private var state
    @State private var selection = Set<UUID>()
    @State private var filter = ""

    private var rows: [Cable] {
        let p = state.project
        guard !filter.isEmpty else { return p.cables }
        return p.cables.filter { c in
            [c.label, c.type.rawValue, c.notes, c.color.rawValue, p.describe(c.from), p.describe(c.to)]
                .contains { $0.localizedCaseInsensitiveContains(filter) }
        }
    }

    var body: some View {
        let project = state.project
        VStack(spacing: 0) {
            HStack {
                TextField("Filter cables", text: $filter)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 260)
                Text(summary).font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Renumber") { state.renumberCables() }
                    .help("Relabel all cables \(project.cableLabelPrefix)-001, -002… in list order")
                Button("Delete", role: .destructive) {
                    state.deleteCables(selection)
                    selection.removeAll()
                }
                .disabled(selection.isEmpty)
                Button {
                    Exporter.saveText(CSV.cableSchedule(project), name: "\(project.name) Cables.csv")
                } label: {
                    Label("Export CSV", systemImage: "square.and.arrow.up")
                }
                Button { state.newCable() } label: { Label("New Cable", systemImage: "plus") }
                    .buttonStyle(.borderedProminent)
            }
            .padding(10)

            Table(rows, selection: $selection) {
                TableColumn("Label") { c in Text(c.label).monospaced() }
                    .width(min: 60, ideal: 70, max: 100)
                TableColumn("Type") { c in Text(c.type.rawValue) }
                    .width(min: 80, ideal: 120)
                TableColumn("From") { c in Text(project.describe(c.from)).help(project.describe(c.from)) }
                TableColumn("To") { c in Text(project.describe(c.to)).help(project.describe(c.to)) }
                TableColumn("Length") { c in Text(Fmt.num(c.lengthFeet, digits: 1, suffix: " ft")) }
                    .width(min: 50, ideal: 60, max: 80)
                TableColumn("Color") { c in
                    HStack(spacing: 4) {
                        Circle().fill(Color(hex: c.color.hex))
                            .overlay(Circle().stroke(Color.secondary.opacity(0.5), lineWidth: 0.5))
                            .frame(width: 10, height: 10)
                        Text(c.color.rawValue)
                    }
                }
                .width(min: 60, ideal: 80, max: 100)
                TableColumn("Notes") { c in Text(c.notes) }
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                if ids.count == 1, let id = ids.first {
                    Button("Edit…") { state.editCable(id) }
                }
                Button("Delete", role: .destructive) {
                    state.deleteCables(ids)
                    selection.subtract(ids)
                }
            } primaryAction: { ids in
                if let id = ids.first { state.editCable(id) }
            }
            .onDeleteCommand {
                state.deleteCables(selection)
                selection.removeAll()
            }
            .overlay {
                if project.cables.isEmpty {
                    ContentUnavailableView {
                        Label("No Cables Yet", systemImage: "cable.connector.horizontal")
                    } description: {
                        Text("Plan every run: click “Connect” next to a port in the inspector, or add one here. "
                             + "Endpoints can be rack gear or off-rack locations like stage pockets and projectors.")
                    } actions: {
                        Button("New Cable") { state.newCable() }
                    }
                }
            }

            CableTotalsBar(project: project)
        }
    }

    private var summary: String {
        let cables = state.project.cables
        let feet = cables.compactMap(\.lengthFeet).reduce(0, +)
        return "\(cables.count) cables · \(Fmt.num(feet)) ft total"
    }
}

struct CableTotalsBar: View {
    let project: Project
    var body: some View {
        let totals = Reports.cableTotals(project)
        if !totals.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(totals) { t in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(t.type.rawValue).font(.caption).foregroundStyle(.secondary)
                            Text("\(t.count) × · \(Fmt.num(t.totalFeet)) ft" +
                                 (t.unknownLengthCount > 0 ? " (+\(t.unknownLengthCount) ?)" : ""))
                                .font(.callout.monospacedDigit())
                        }
                    }
                }
                .padding(10)
            }
            .background(.bar)
        }
    }
}

// MARK: - Editor

struct CableEditorView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let context: CableEditorContext
    @State private var cable: Cable
    @State private var length: String

    init(context: CableEditorContext) {
        self.context = context
        _cable = State(initialValue: context.cable)
        _length = State(initialValue: Fmt.text(context.cable.lengthFeet))
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Cable") {
                    TextField("Label", text: $cable.label)
                    Picker("Type", selection: $cable.type) {
                        ForEach(CableType.allCases) { t in Text(t.rawValue).tag(t) }
                    }
                    Picker("Color", selection: $cable.color) {
                        ForEach(CableColor.allCases) { c in Text(c.rawValue).tag(c) }
                    }
                    TextField("Length (ft)", text: $length, prompt: Text("include service loop"))
                }
                Section("From") { EndpointPicker(end: $cable.from) }
                Section("To") { EndpointPicker(end: $cable.to) }
                Section("Notes") {
                    TextField("Notes", text: $cable.notes, axis: .vertical).lineLimit(2...6)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if !context.isNew {
                    Button("Delete", role: .destructive) {
                        state.deleteCables([cable.id])
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(context.isNew ? "Add Cable" : "Save") {
                    var c = cable
                    c.lengthFeet = Fmt.parse(length)
                    state.saveCable(c, isNew: context.isNew)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 560, height: 640)
        .onChange(of: cable.from.portID) { _, _ in suggestType() }
        .onChange(of: cable.to.portID) { _, _ in suggestType() }
    }

    /// Picks a sensible cable type from the connector when the user hasn't chosen one.
    private func suggestType() {
        guard cable.type == .other else { return }
        for end in [cable.from, cable.to] {
            if let pid = end.placementID, let p = state.project.placement(id: pid),
               let port = state.gear(id: p.gearID)?.port(id: end.portID) {
                cable.type = CableType.suggested(for: port.kind)
                return
            }
        }
    }
}

struct EndpointPicker: View {
    @Environment(AppState.self) private var state
    @Binding var end: CableEnd

    var body: some View {
        Picker("Device", selection: Binding(
            get: { end.placementID },
            set: { id in
                end.placementID = id
                end.portID = nil
            })) {
            Text("Off-rack location…").tag(UUID?.none)
            ForEach(state.project.racks) { rack in
                Section(rack.name) {
                    ForEach(rack.placements.sorted { $0.bottomU > $1.bottomU }) { p in
                        Text(state.project.displayName(of: p)).tag(UUID?.some(p.id))
                    }
                }
            }
        }
        if let pid = end.placementID, let p = state.project.placement(id: pid), let g = state.gear(id: p.gearID) {
            Picker("Port", selection: $end.portID) {
                Text(g.ports.isEmpty ? "No ports defined" : "—").tag(UUID?.none)
                ForEach(g.ports) { port in
                    let used = state.project.cable(attachedTo: pid, portID: port.id) != nil
                    Text("\(port.name) · \(port.kind.rawValue)\(used ? "  (in use)" : "")")
                        .tag(UUID?.some(port.id))
                }
            }
        } else {
            TextField("Location", text: $end.externalName, prompt: Text("e.g. Stage Pocket SL-2, Projector 1, Booth wall plate"))
        }
    }
}
