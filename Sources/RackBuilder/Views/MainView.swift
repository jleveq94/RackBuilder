import SwiftUI
import RackCore

struct MainView: View {
    @Environment(AppState.self) private var state
    @Environment(\.undoManager) private var undoManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var state = state
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 440)
        } detail: {
            WorkspaceView()
        }
        .inspector(isPresented: $state.showInspector) {
            InspectorView()
                .inspectorColumnWidth(min: 280, ideal: 320, max: 460)
        }
        .navigationTitle(state.project.name)
        .navigationSubtitle(state.project.venue)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $state.mode) {
                    ForEach(WorkspaceMode.allCases) { m in
                        Label(m.rawValue, systemImage: m.symbol).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.titleOnly)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if state.mode == .elevation {
                    Picker("Face", selection: $state.viewFace) {
                        ForEach(RackFace.allCases) { f in Text(f.rawValue).tag(f) }
                    }
                    .pickerStyle(.segmented)
                    .help("Show the front or rear of every rack (⌘1 / ⌘2)")

                    ControlGroup {
                        Button { state.zoom = max(0.4, state.zoom - 0.15) } label: {
                            Image(systemName: "minus.magnifyingglass")
                        }
                        Button { state.zoom = min(2.5, state.zoom + 0.15) } label: {
                            Image(systemName: "plus.magnifyingglass")
                        }
                    }
                    .help("Zoom")
                }
                Menu {
                    ForEach([4, 6, 8, 10, 12, 14, 16, 20, 24, 42], id: \.self) { u in
                        Button("\(u)U Rack") { state.addRack(units: u) }
                    }
                } label: {
                    Label("Add Rack", systemImage: "plus.rectangle.on.rectangle")
                }
                .help("Add a rack")

                Button { openWindow(id: "importer") } label: {
                    Label("Import Gear", systemImage: "globe")
                }
                .help("Search B&H, Sweetwater and more, and import gear photos and specs")

                Menu {
                    Button("Rack Elevations (PDF)…") { Exporter.exportElevations(state.project, asPDF: true) }
                    Button("Rack Elevations (PNG)…") { Exporter.exportElevations(state.project, asPDF: false) }
                    Divider()
                    Button("Cable Schedule (CSV)…") {
                        Exporter.saveText(CSV.cableSchedule(state.project), name: "\(state.project.name) Cables.csv")
                    }
                    Button("Bill of Materials (CSV)…") {
                        Exporter.saveText(CSV.billOfMaterials(state.project), name: "\(state.project.name) BOM.csv")
                    }
                    Button("Rack Layout (CSV)…") {
                        Exporter.saveText(CSV.rackLayout(state.project), name: "\(state.project.name) Layout.csv")
                    }
                    Button("Power Report (CSV)…") {
                        Exporter.saveText(CSV.powerReport(state.project), name: "\(state.project.name) Power.csv")
                    }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }

                Button { state.showInspector.toggle() } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Show or hide the inspector")
            }
        }
        .sheet(item: $state.gearEditor) { ctx in
            GearEditorView(context: ctx)
        }
        .sheet(item: $state.cableEditor) { ctx in
            CableEditorView(context: ctx)
        }
        .overlay(alignment: .bottom) {
            if let message = state.toast {
                Text(message)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(radius: 6)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { state.toast = nil }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: state.toast)
        .onAppear { state.undoManager = undoManager }
        .onChange(of: undoManager) { _, newValue in state.undoManager = newValue }
    }
}

struct WorkspaceView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        switch state.mode {
        case .elevation: ElevationView()
        case .cables: CablesView()
        case .power: PowerView()
        case .bom: BOMView()
        }
    }
}

// MARK: - Elevation

struct ElevationView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        if state.project.racks.isEmpty {
            ContentUnavailableView {
                Label("No Racks Yet", systemImage: "server.rack")
            } description: {
                Text("Add a rack, then drag gear from the library onto it.")
            } actions: {
                Button("Add 12U Rack") { state.addRack(units: 12) }
            }
        } else {
            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 48) {
                    ForEach(state.project.racks) { rack in
                        RackElevation(
                            rack: rack,
                            project: state.project,
                            face: state.viewFace,
                            scale: 22 * state.zoom,
                            selectedPlacementID: state.selectedPlacementID,
                            highlighted: state.connectedToSelection,
                            isSelectedRack: rack.id == state.selectedRackID,
                            summary: PowerCalculator.summarize(rack: rack, project: state.project),
                            interaction: interaction(for: rack))
                    }
                }
                .padding(40)
            }
            .background(Color(nsColor: .underPageBackgroundColor))
            .focusable()
            .focusEffectDisabled()
            .onDeleteCommand {
                if let id = state.selectedPlacementID { state.removePlacement(id) }
            }
            .onMoveCommand { direction in
                guard let id = state.selectedPlacementID else { return }
                switch direction {
                case .up: state.nudge(id, by: 1)
                case .down: state.nudge(id, by: -1)
                default: break
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text("Drag gear from the library onto a rack · Click to select · ↑/↓ to move · ⌫ to remove · Right-click for more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
    }

    private func interaction(for rack: Rack) -> RackInteraction {
        let state = self.state
        return RackInteraction(
            onSelectPlacement: { id in
                state.selectedRackID = rack.id
                state.selectedPlacementID = id
            },
            onSelectRack: {
                state.selectedRackID = rack.id
                state.selectedPlacementID = nil
            },
            onDrop: { payload, cursorU in state.handleDrop(payload, rackID: rack.id, cursorU: cursorU) },
            onEditGear: { id in state.editProjectGear(for: id) },
            onRemove: { id in state.removePlacement(id) },
            onDuplicate: { id in state.duplicatePlacement(id) },
            onFlip: { id in state.flipFace(id) },
            onNewCable: { id in state.newCable(from: id) })
    }
}
