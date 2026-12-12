import SwiftUI
import RackCore

struct SidebarView: View {
    var body: some View {
        VSplitView {
            RackListView()
                .frame(minHeight: 140, idealHeight: 210)
            LibraryView()
                .frame(minHeight: 260)
        }
    }
}

struct RackListView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        List(selection: Binding(get: { state.selectedRackID }, set: { state.selectRack($0) })) {
            Section("Racks") {
                ForEach(state.project.racks) { rack in
                    let s = PowerCalculator.summarize(rack: rack, project: state.project)
                    HStack {
                        Image(systemName: "server.rack")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(rack.name)
                            Text("\(rack.units)U · \(s.freeUnits)U free" + (rack.location.isEmpty ? "" : " · \(rack.location)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Circle()
                            .fill(s.status == .ok ? Color.green : (s.status == .warning ? Color.orange : Color.red))
                            .frame(width: 7, height: 7)
                            .help("Power: \(s.status.rawValue)")
                    }
                    .tag(rack.id)
                    .contextMenu {
                        Button("Duplicate Rack") { state.duplicateRack(rack.id) }
                        Button("Fill Empty Space With Blanks") { state.fillWithBlanks(rack.id) }
                        Divider()
                        Button("Delete Rack", role: .destructive) { state.deleteRack(rack.id) }
                    }
                }
                .onMove { from, to in state.moveRacks(from: from, to: to) }
            }
        }
        .listStyle(.sidebar)
    }
}

struct LibraryView: View {
    @Environment(AppState.self) private var state
    @Environment(\.openWindow) private var openWindow
    @State private var search = ""
    @State private var category: GearCategory? = nil

    private var filtered: [GearItem] {
        state.library
            .filter { category == nil || $0.category == category }
            .filter { g in
                search.isEmpty || g.displayName.localizedCaseInsensitiveContains(search)
                    || g.category.rawValue.localizedCaseInsensitiveContains(search)
                    || g.notes.localizedCaseInsensitiveContains(search)
            }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private struct Group: Identifiable {
        var category: GearCategory
        var items: [GearItem]
        var id: GearCategory { category }
    }

    private var groups: [Group] {
        let items = filtered
        return GearCategory.allCases.compactMap { c in
            let inCat = items.filter { $0.category == c }
            return inCat.isEmpty ? nil : Group(category: c, items: inCat)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Gear Library").font(.headline)
                Text("\(state.library.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { openWindow(id: "importer") } label: { Image(systemName: "globe") }
                    .buttonStyle(.borderless)
                    .help("Import gear from B&H, Sweetwater, manufacturer sites…")
                Button { state.newLibraryGear() } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("New gear item")
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)

            HStack(spacing: 6) {
                TextField("Search gear", text: $search)
                    .textFieldStyle(.roundedBorder)
                Picker("Category", selection: $category) {
                    Text("All").tag(GearCategory?.none)
                    Divider()
                    ForEach(GearCategory.allCases) { c in
                        Text(c.rawValue).tag(GearCategory?.some(c))
                    }
                }
                .labelsHidden()
                .frame(width: 96)
            }
            .padding(.horizontal, 10)

            List {
                ForEach(groups) { group in
                    Section(group.category.rawValue) {
                        ForEach(group.items) { g in
                            LibraryRow(gear: g)
                                .draggable(DragPayload.gear(g.id)) {
                                    GearFaceView(gear: g, scale: 10)
                                        .frame(width: 190 * CGFloat(g.width.fraction), height: 17.5 * CGFloat(g.rackUnits))
                                }
                                .contextMenu { menu(for: g) }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if groups.isEmpty {
                    Text(search.isEmpty ? "No gear yet. Use the globe button to import some." : "No matches.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }

            Text("Drag onto a rack, or right-click › Add to Rack")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func menu(for g: GearItem) -> some View {
        if let rack = state.currentRack {
            Button("Add to \(rack.name)") {
                state.place(gear: g, rackID: rack.id, bottomU: nil, face: state.viewFace)
            }
        }
        Menu("Add to Rack") {
            ForEach(state.project.racks) { rack in
                Button(rack.name) { state.place(gear: g, rackID: rack.id, bottomU: nil, face: state.viewFace) }
            }
        }
        Divider()
        Button("Edit…") { state.editLibraryGear(g) }
        Button("Duplicate") { state.duplicateLibraryGear(g) }
        if let url = URL(string: g.productURL), !g.productURL.isEmpty {
            Link("Open Product Page", destination: url)
        }
        Divider()
        Button("Delete From Library", role: .destructive) { state.deleteLibraryGear(g.id) }
    }
}

struct LibraryRow: View {
    let gear: GearItem

    var body: some View {
        HStack(spacing: 8) {
            GearFaceView(gear: gear, scale: 4)
                .frame(width: 76 * CGFloat(gear.width.fraction), height: 7 * CGFloat(min(gear.rackUnits, 4)))
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .frame(width: 76, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(gear.displayName).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private var detail: String {
        var parts = [gear.width == .full ? "\(gear.rackUnits)U" : "\(gear.rackUnits)U \(gear.width.shortLabel) rack"]
        if gear.holdsGear { parts.append("shelf") }
        if let w = gear.powerWatts, w > 0 { parts.append(Fmt.num(w, suffix: " W")) }
        if let d = gear.depthInches { parts.append(Fmt.num(d, digits: 1, suffix: "\" deep")) }
        if !gear.ports.isEmpty { parts.append("\(gear.ports.count) ports") }
        if gear.frontImage == nil { parts.append("no photo") }
        return parts.joined(separator: " · ")
    }
}
