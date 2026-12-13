import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RackCore

enum WorkspaceMode: String, CaseIterable, Identifiable {
    case elevation = "Racks"
    case cables = "Cables"
    case power = "Power"
    case bom = "Bill of Materials"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .elevation: return "server.rack"
        case .cables: return "cable.connector.horizontal"
        case .power: return "bolt.fill"
        case .bom: return "list.bullet.rectangle"
        }
    }
}

struct GearEditorContext: Identifiable {
    enum Target { case library, project }
    let id = UUID()
    var gear: GearItem
    var target: Target
    var isNew: Bool
}

struct CableEditorContext: Identifiable {
    let id = UUID()
    var cable: Cable
    var isNew: Bool
}

/// Drag & drop payloads (plain strings so they work with `.draggable`).
enum DragPayload {
    static let gearPrefix = "rackbuilder-gear:"
    static let placementPrefix = "rackbuilder-placement:"
    static func gear(_ id: UUID) -> String { gearPrefix + id.uuidString }
    static func placement(_ id: UUID) -> String { placementPrefix + id.uuidString }
}

@Observable
@MainActor
final class AppState {
    static let shared = AppState()

    // Document
    private(set) var project: Project
    private(set) var projectURL: URL? = nil
    private(set) var library: [GearItem] = []

    // UI state
    var selectedRackID: UUID? = nil
    var selectedPlacementID: UUID? = nil
    var mode: WorkspaceMode = .elevation
    var viewFace: RackFace = .front
    var zoom: Double = 1.0
    var showInspector = true
    /// Show the selected rack's front and rear side by side.
    var showBothFaces = false
    var gearEditor: GearEditorContext? = nil
    var cableEditor: CableEditorContext? = nil
    var toast: String? = nil

    @ObservationIgnored var undoManager: UndoManager? = nil
    @ObservationIgnored private var saveTask: Task<Void, Never>? = nil
    @ObservationIgnored private var toastTask: Task<Void, Never>? = nil
    @ObservationIgnored private var lastUndoAction: String? = nil
    @ObservationIgnored private var lastUndoTime = Date.distantPast

    init() {
        // Library
        if let file = try? Storage.load(LibraryFile.self, from: Storage.libraryURL) {
            library = file.items
        } else {
            library = StarterLibrary.items
        }
        // Last project
        var loaded: (Project, URL)?
        // Fall back to the setting saved when run from Xcode (different defaults
        // domain), then to the most recently edited project file.
        let lastPath = UserDefaults.standard.string(forKey: Storage.lastProjectKey)
            ?? UserDefaults(suiteName: "RackBuilder")?.string(forKey: Storage.lastProjectKey)
            ?? Storage.mostRecentProjectURL()?.path
        if let path = lastPath {
            let url = URL(fileURLWithPath: path)
            if let p = try? Storage.load(Project.self, from: url) { loaded = (p, url) }
        }
        if let loaded {
            project = loaded.0
            projectURL = loaded.1
        } else {
            project = Project.newDefault()
            projectURL = nil
        }
        selectedRackID = project.racks.first?.id
        saveLibrary()
    }

    // MARK: - Lookup

    func gear(id: UUID) -> GearItem? {
        project.gear(id: id) ?? library.first { $0.id == id }
    }

    var lookup: (UUID) -> GearItem? { { [weak self] id in self?.gear(id: id) } }

    var selectedRack: Rack? {
        guard let id = selectedRackID else { return nil }
        return project.racks.first { $0.id == id }
    }

    /// The rack shown in the editor: the selected one, or the first.
    var currentRack: Rack? { selectedRack ?? project.racks.first }

    var currentRackIndex: Int? { currentRack.flatMap { project.rackIndex(id: $0.id) } }

    /// Cycles through racks (wraps around).
    func selectAdjacentRack(_ delta: Int) {
        guard !project.racks.isEmpty else { return }
        let i = currentRackIndex ?? 0
        let n = project.racks.count
        selectRack(project.racks[((i + delta) % n + n) % n].id)
    }

    var selectedPlacement: Placement? {
        selectedPlacementID.flatMap { project.placement(id: $0) }
    }

    /// Devices cabled to the selected device (highlighted in the elevation).
    var connectedToSelection: Set<UUID> {
        guard let sel = selectedPlacementID else { return [] }
        var ids = Set<UUID>()
        for c in project.cables(attachedTo: sel) {
            if let a = c.from.placementID, a != sel { ids.insert(a) }
            if let b = c.to.placementID, b != sel { ids.insert(b) }
        }
        return ids
    }

    // MARK: - Mutation, undo, autosave

    /// Every project change goes through here so it is undoable and autosaved.
    func update(_ actionName: String, _ change: (inout Project) -> Void) {
        let before = project
        var after = project
        change(&after)
        guard after != before else { return }
        project = after
        registerUndo(previous: before, actionName: actionName, coalesce: true)
        scheduleSave()
    }

    private func registerUndo(previous: Project, actionName: String, coalesce: Bool) {
        guard let um = undoManager else { return }
        // Typing in a text field produces many updates; group them.
        let now = Date()
        if coalesce, actionName == lastUndoAction, now.timeIntervalSince(lastUndoTime) < 1.5,
           !um.isUndoing, !um.isRedoing {
            lastUndoTime = now
            return
        }
        lastUndoAction = actionName
        lastUndoTime = now
        um.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated {
                let current = target.project
                target.project = previous
                target.lastUndoAction = nil
                target.registerUndo(previous: current, actionName: actionName, coalesce: false)
                target.validateSelection()
                target.scheduleSave()
            }
        }
        um.setActionName(actionName)
    }

    private func validateSelection() {
        if let id = selectedPlacementID, project.placement(id: id) == nil { selectedPlacementID = nil }
        if let id = selectedRackID, project.rackIndex(id: id) == nil { selectedRackID = project.racks.first?.id }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            self?.saveProjectNow()
        }
    }

    func saveProjectNow() {
        let url = projectURL ?? Storage.newProjectURL(for: project)
        do {
            try Storage.save(project, to: url)
            if projectURL != url { projectURL = url }
            UserDefaults.standard.set(url.path, forKey: Storage.lastProjectKey)
        } catch {
            show("Couldn't save: \(error.localizedDescription)")
        }
    }

    func saveLibrary() {
        do { try Storage.save(LibraryFile(items: library), to: Storage.libraryURL) }
        catch { show("Couldn't save library: \(error.localizedDescription)") }
    }

    func show(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: - Bindings for inspector forms

    func projectBinding<T>(_ kp: WritableKeyPath<Project, T>, _ action: String) -> Binding<T> {
        Binding(get: { self.project[keyPath: kp] },
                set: { v in self.update(action) { $0[keyPath: kp] = v } })
    }

    func rackBinding<T>(_ rack: Rack, _ kp: WritableKeyPath<Rack, T>, _ action: String) -> Binding<T> {
        let id = rack.id
        let fallback = rack[keyPath: kp]
        return Binding(
            get: { self.project.racks.first { $0.id == id }?[keyPath: kp] ?? fallback },
            set: { v in
                self.update(action) { p in
                    if let i = p.rackIndex(id: id) { p.racks[i][keyPath: kp] = v }
                }
            })
    }

    func placementBinding<T>(_ placement: Placement, _ kp: WritableKeyPath<Placement, T>,
                             _ action: String) -> Binding<T> {
        let id = placement.id
        let fallback = placement[keyPath: kp]
        return Binding(
            get: { self.project.placement(id: id)?[keyPath: kp] ?? fallback },
            set: { v in
                self.update(action) { p in
                    if let loc = p.locate(placementID: id) {
                        p.racks[loc.rackIndex].placements[loc.placementIndex][keyPath: kp] = v
                    }
                }
            })
    }

    // MARK: - Racks

    func selectRack(_ id: UUID?) {
        selectedRackID = id
        if let pid = selectedPlacementID, project.rack(containing: pid)?.id != id {
            selectedPlacementID = nil
        }
    }

    func addRack(units: Int) {
        let rack = Rack(name: "Rack \(project.racks.count + 1)", units: units)
        update("Add Rack") { $0.racks.append(rack) }
        selectedRackID = rack.id
        selectedPlacementID = nil
        mode = .elevation
    }

    func duplicateRack(_ id: UUID) {
        guard let src = project.racks.first(where: { $0.id == id }) else { return }
        var copy = src
        copy.id = UUID()
        copy.name = src.name + " Copy"
        copy.placements = src.placements.map { p in
            var n = p
            n.id = UUID()
            return n
        }
        update("Duplicate Rack") { p in
            let idx = (p.rackIndex(id: id) ?? p.racks.count - 1) + 1
            p.racks.insert(copy, at: idx)
        }
        selectedRackID = copy.id
    }

    func deleteRack(_ id: UUID) {
        update("Delete Rack") { $0.removeRack(id: id) }
        validateSelection()
    }

    func moveRacks(from: IndexSet, to: Int) {
        update("Reorder Racks") { $0.racks.move(fromOffsets: from, toOffset: to) }
    }

    func setRackUnits(_ rack: Rack, _ units: Int) {
        let u = max(1, min(60, units))
        // Every device must still fit.
        for p in rack.placements {
            let top = p.bottomU + (gear(id: p.gearID)?.rackUnits ?? 1) - 1
            if top > u {
                show("Move \(project.displayName(of: p)) down before shrinking the rack.")
                return
            }
        }
        update("Change Rack Height") { p in
            if let i = p.rackIndex(id: rack.id) { p.racks[i].units = u }
        }
    }

    // MARK: - Placements

    /// Handles a drop of library gear or an existing device onto a rack.
    /// `cursorU` is the U under the pointer; multi-U gear is centered on it.
    @discardableResult
    func handleDrop(_ payload: String, rackID: UUID, cursorU: Int, column: Int = 0,
                    face: RackFace? = nil) -> Bool {
        if payload.hasPrefix(DragPayload.gearPrefix),
           let id = UUID(uuidString: String(payload.dropFirst(DragPayload.gearPrefix.count))),
           let g = gear(id: id) {
            let top = cursorU + (g.rackUnits - 1) / 2
            return place(gear: g, rackID: rackID, bottomU: top - g.rackUnits + 1,
                         column: startColumn(for: g, cursor: column), face: face ?? viewFace)
        }
        if payload.hasPrefix(DragPayload.placementPrefix),
           let id = UUID(uuidString: String(payload.dropFirst(DragPayload.placementPrefix.count))),
           let p = project.placement(id: id), let g = gear(id: p.gearID) {
            let top = cursorU + (g.rackUnits - 1) / 2
            // Moving keeps the device on its current rails; use "Move to Rear/Front Rails" to flip.
            return move(placementID: id, toRack: rackID, bottomU: top - g.rackUnits + 1,
                        column: startColumn(for: g, cursor: column))
        }
        return false
    }

    /// Centers a narrow device on the pointer: drop it in the middle of the rack
    /// and it lands centered, near an edge and it lands on that side.
    private func startColumn(for g: GearItem, cursor: Int) -> Int {
        g.width.snap(column: cursor - g.width.columns / 2 + 1)
    }

    /// Mounts gear (copying it into the project). `bottomU == nil` = first free slot.
    @discardableResult
    func place(gear g: GearItem, rackID: UUID, bottomU: Int?, column: Int = 0, face: RackFace) -> Bool {
        guard let rack = project.racks.first(where: { $0.id == rackID }) else { return false }
        let target: RackSlot?
        if let bottomU {
            target = RackLayout.nearestFreeSlot(to: bottomU, column: column, for: g, face: face, in: rack,
                                                lookup: lookup)
            if target == nil {
                let issue = RackLayout.check(gear: g, bottomU: bottomU, column: column, face: face, in: rack,
                                             lookup: lookup)
                show(issue.map { RackLayout.describe($0, project: project) } ?? "That spot isn't available.")
                return false
            }
        } else {
            target = RackLayout.firstFreeSlot(for: g, face: face, in: rack, lookup: lookup)
            if target == nil {
                show("\(rack.name) has no free \(g.rackUnits)U space on the \(face.rawValue.lowercased()) rails.")
                return false
            }
        }
        guard let slot = target else { return false }
        let placement = Placement(gearID: g.id, bottomU: slot.bottomU, face: face, column: slot.column)
        update("Add \(g.displayName)") { p in
            p.adopt(g)
            if let i = p.rackIndex(id: rackID) { p.racks[i].placements.append(placement) }
        }
        selectedRackID = rackID
        selectedPlacementID = placement.id
        return true
    }

    @discardableResult
    func move(placementID: UUID, toRack rackID: UUID, bottomU: Int, column: Int? = nil,
              face: RackFace? = nil) -> Bool {
        guard let p = project.placement(id: placementID), let g = gear(id: p.gearID),
              let rack = project.racks.first(where: { $0.id == rackID }) else { return false }
        let f = face ?? p.face
        let col = column ?? p.column

        // A shelf carries whatever is sitting on it.
        if g.holdsGear, let source = project.rack(containing: placementID) {
            let riders = RackLayout.riders(of: p, in: source, lookup: lookup)
            if !riders.isEmpty {
                return moveShelfGroup(p, riders: riders, toRack: rack, bottomU: bottomU, face: f)
            }
        }

        guard let slot = RackLayout.nearestFreeSlot(to: bottomU, column: col, for: g, face: f, in: rack,
                                                    ignoring: placementID, lookup: lookup) else {
            let issue = RackLayout.check(gear: g, bottomU: bottomU, column: col, face: f, in: rack,
                                         ignoring: placementID, lookup: lookup)
            show(issue.map { RackLayout.describe($0, project: project) } ?? "Can't move there.")
            return false
        }
        update("Move \(project.displayName(of: p))") { proj in
            guard let loc = proj.locate(placementID: placementID),
                  let dest = proj.rackIndex(id: rackID) else { return }
            var moved = proj.racks[loc.rackIndex].placements.remove(at: loc.placementIndex)
            moved.bottomU = slot.bottomU
            moved.column = slot.column
            moved.face = f
            proj.racks[dest].placements.append(moved)
        }
        selectedRackID = rackID
        selectedPlacementID = placementID
        return true
    }

    private func moveShelfGroup(_ shelf: Placement, riders: [Placement], toRack rack: Rack,
                                bottomU: Int, face: RackFace) -> Bool {
        guard let b = RackLayout.nearestGroupSlot(shelf: shelf, riders: riders, to: bottomU, face: face,
                                                  in: rack, lookup: lookup) else {
            show("Not enough room there for the shelf and the \(riders.count) item(s) on it.")
            return false
        }
        let delta = b - shelf.bottomU
        let ids = Set(riders.map(\.id)).union([shelf.id])
        let moved: [Placement] = ([shelf] + riders).map { p in
            var m = p
            m.bottomU += delta
            m.face = face
            return m
        }
        let n = riders.count
        update("Move \(project.displayName(of: shelf)) + \(n) item\(n == 1 ? "" : "s")") { proj in
            for i in proj.racks.indices { proj.racks[i].placements.removeAll { ids.contains($0.id) } }
            if let dest = proj.rackIndex(id: rack.id) { proj.racks[dest].placements.append(contentsOf: moved) }
        }
        selectedRackID = rack.id
        selectedPlacementID = shelf.id
        return true
    }

    /// Whether a device (or a shelf with its gear) could sit at `bottomU` exactly.
    private func canSit(_ p: Placement, gear g: GearItem, in rack: Rack, bottomU: Int) -> Bool {
        if g.holdsGear {
            let riders = RackLayout.riders(of: p, in: rack, lookup: lookup)
            if !riders.isEmpty {
                return RackLayout.nearestGroupSlot(shelf: p, riders: riders, to: bottomU, face: p.face, in: rack,
                                                   maxDistance: 0, lookup: lookup) != nil
            }
        }
        return RackLayout.check(gear: g, bottomU: bottomU, column: p.column, face: p.face, in: rack,
                                ignoring: p.id, lookup: lookup) == nil
    }

    func nudge(_ placementID: UUID, by delta: Int) {
        guard let p = project.placement(id: placementID), let rack = project.rack(containing: placementID),
              let g = gear(id: p.gearID) else { return }
        // Jump over occupied space in the direction of travel, keeping the same column.
        var b = p.bottomU + delta
        while b >= 1 && b + g.rackUnits - 1 <= rack.units {
            if canSit(p, gear: g, in: rack, bottomU: b) {
                _ = move(placementID: placementID, toRack: rack.id, bottomU: b, column: p.column)
                return
            }
            b += delta
        }
        NSSound.beep()
    }

    /// Slides a half/third-rack device left or right within its rack space.
    func nudgeSideways(_ placementID: UUID, by delta: Int) {
        guard let p = project.placement(id: placementID), let rack = project.rack(containing: placementID),
              let g = gear(id: p.gearID), g.width != .full else { NSSound.beep(); return }
        let positions = g.width.positions
        guard var i = positions.firstIndex(of: g.width.snap(column: p.column)) else { return }
        i += delta
        while i >= 0 && i < positions.count {
            if RackLayout.check(gear: g, bottomU: p.bottomU, column: positions[i], face: p.face, in: rack,
                                ignoring: placementID, lookup: lookup) == nil {
                update("Move \(project.displayName(of: p))") { proj in
                    if let loc = proj.locate(placementID: placementID) {
                        proj.racks[loc.rackIndex].placements[loc.placementIndex].column = positions[i]
                    }
                }
                return
            }
            i += delta
        }
        NSSound.beep()
    }

    /// Puts a half/third-rack device at a specific position (left, center, right).
    func setColumn(_ placementID: UUID, _ column: Int) {
        guard let p = project.placement(id: placementID), let rack = project.rack(containing: placementID),
              let g = gear(id: p.gearID) else { return }
        let col = g.width.snap(column: column)
        guard col != p.column else { return }
        if let issue = RackLayout.check(gear: g, bottomU: p.bottomU, column: col, face: p.face, in: rack,
                                        ignoring: placementID, lookup: lookup) {
            show(RackLayout.describe(issue, project: project))
            return
        }
        update("Move \(project.displayName(of: p))") { proj in
            if let loc = proj.locate(placementID: placementID) {
                proj.racks[loc.rackIndex].placements[loc.placementIndex].column = col
            }
        }
    }

    func flipFace(_ placementID: UUID) {
        guard let p = project.placement(id: placementID), let rack = project.rack(containing: placementID) else { return }
        _ = move(placementID: placementID, toRack: rack.id, bottomU: p.bottomU, face: p.face.opposite)
    }

    func removePlacement(_ id: UUID) {
        let name = project.placement(id: id).map { project.displayName(of: $0) } ?? "Device"
        update("Remove \(name)") { $0.removePlacement(id: id) }
        if selectedPlacementID == id { selectedPlacementID = nil }
    }

    func duplicatePlacement(_ id: UUID) {
        guard let p = project.placement(id: id), let g = gear(id: p.gearID),
              let rack = project.rack(containing: id),
              let slot = RackLayout.firstFreeSlot(for: g, face: p.face, in: rack, lookup: lookup) else {
            show("No free space for a duplicate in this rack.")
            return
        }
        var copy = p
        copy.id = UUID()
        copy.bottomU = slot.bottomU
        copy.column = slot.column
        update("Duplicate") { proj in
            if let i = proj.rackIndex(id: rack.id) { proj.racks[i].placements.append(copy) }
        }
        selectedPlacementID = copy.id
    }

    /// Fills every empty space in a rack with blank panels from the library.
    func fillWithBlanks(_ rackID: UUID) {
        guard let rack = project.racks.first(where: { $0.id == rackID }) else { return }
        let blanks = library.filter { $0.category == .accessory && $0.model.localizedCaseInsensitiveContains("blank") }
        let one = blanks.first { $0.rackUnits == 1 }
        let two = blanks.first { $0.rackUnits == 2 }
        guard let one else { show("Add a 1U blank panel to your library first."); return }
        var newPlacements: [Placement] = []
        var adopted: [GearItem] = []
        for span in RackLayout.emptySpans(in: rack, lookup: lookup) {
            var top = span.upperBound
            while top >= span.lowerBound {
                let remaining = top - span.lowerBound + 1
                let panel = (remaining >= 2 ? two : nil) ?? one
                let b = top - panel.rackUnits + 1
                if RackLayout.check(gear: panel, bottomU: b, face: .front, in: rack, lookup: lookup) == nil {
                    newPlacements.append(Placement(gearID: panel.id, bottomU: b, face: .front))
                    adopted.append(panel)
                }
                top -= panel.rackUnits
            }
        }
        guard !newPlacements.isEmpty else { show("No empty front space to fill."); return }
        update("Fill With Blanks") { p in
            adopted.forEach { p.adopt($0) }
            if let i = p.rackIndex(id: rackID) { p.racks[i].placements.append(contentsOf: newPlacements) }
        }
    }

    // MARK: - Gear editing

    func newLibraryGear() {
        gearEditor = GearEditorContext(gear: GearItem(), target: .library, isNew: true)
    }

    func editLibraryGear(_ g: GearItem) {
        gearEditor = GearEditorContext(gear: g, target: .library, isNew: false)
    }

    func editProjectGear(for placementID: UUID) {
        guard let p = project.placement(id: placementID), let g = gear(id: p.gearID) else { return }
        gearEditor = GearEditorContext(gear: g, target: .project, isNew: false)
    }

    /// Saves an edited item. Library and project copies can be kept in sync.
    func saveGear(_ g: GearItem, toLibrary: Bool, toProject: Bool) {
        if toLibrary {
            if let i = library.firstIndex(where: { $0.id == g.id }) { library[i] = g } else { library.append(g) }
            saveLibrary()
        }
        if toProject, project.gear(id: g.id) != nil {
            update("Edit \(g.displayName)") { $0.replaceGear(g) }
        }
    }

    func deleteLibraryGear(_ id: UUID) {
        library.removeAll { $0.id == id }
        saveLibrary()
    }

    func duplicateLibraryGear(_ g: GearItem) {
        var copy = g
        copy.id = UUID()
        copy.model += " Copy"
        library.append(copy)
        saveLibrary()
        editLibraryGear(copy)
    }

    func restoreStarterItems() {
        let existing = Set(library.map(\.displayName))
        let missing = StarterLibrary.items.filter { !existing.contains($0.displayName) }
        library.append(contentsOf: missing)
        saveLibrary()
        show(missing.isEmpty ? "Starter items are already in your library." : "Added \(missing.count) starter items.")
    }

    /// Pushes newer library versions (e.g. you added a photo later) into this project.
    func refreshProjectGearFromLibrary() {
        var count = 0
        update("Refresh Gear From Library") { p in
            for i in p.gear.indices {
                if let lib = self.library.first(where: { $0.id == p.gear[i].id }), lib != p.gear[i] {
                    p.gear[i] = lib
                    count += 1
                }
            }
        }
        show(count == 0 ? "Project gear already matches the library." : "Updated \(count) item(s) from the library.")
    }

    // MARK: - Cables

    func newCable(from placementID: UUID? = nil, port: GearPort? = nil) {
        var cable = Cable()
        cable.from = CableEnd(placementID: placementID, portID: port?.id)
        if let port { cable.type = CableType.suggested(for: port.kind) }
        var p = project
        cable.label = p.makeCableLabel()
        cableEditor = CableEditorContext(cable: cable, isNew: true)
    }

    func editCable(_ id: UUID) {
        guard let c = project.cables.first(where: { $0.id == id }) else { return }
        cableEditor = CableEditorContext(cable: c, isNew: false)
    }

    func saveCable(_ cable: Cable, isNew: Bool) {
        update(isNew ? "Add Cable" : "Edit Cable") { p in
            if let i = p.cables.firstIndex(where: { $0.id == cable.id }) {
                p.cables[i] = cable
            } else {
                p.cables.append(cable)
                p.nextCableNumber += 1
            }
        }
    }

    func deleteCables(_ ids: Set<UUID>) {
        update(ids.count == 1 ? "Delete Cable" : "Delete Cables") { p in
            p.cables.removeAll { ids.contains($0.id) }
        }
    }

    func renumberCables() {
        update("Renumber Cables") { $0.renumberCables() }
    }

    // MARK: - Files

    func newProject() {
        saveProjectNow()
        project = Project.newDefault()
        projectURL = nil
        undoManager?.removeAllActions()
        selectedRackID = project.racks.first?.id
        selectedPlacementID = nil
        saveProjectNow()
    }

    func openProject() {
        let panel = NSOpenPanel()
        // Filter by extension ourselves rather than by UTType: when the app isn't
        // registered with Launch Services (e.g. run from Xcode) the type lookup can
        // grey out perfectly good project files.
        let filter = ProjectFileFilter()
        panel.delegate = filter
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a RackBuilder project (.rackbuilder)"
        panel.directoryURL = projectURL?.deletingLastPathComponent() ?? Storage.projectsDirectory
        let result = panel.runModal()
        withExtendedLifetime(filter) {}
        guard result == .OK, let url = panel.url else { return }
        openProject(at: url)
    }

    func openProject(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let p: Project
        do {
            p = try Storage.load(Project.self, from: url)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Couldn't open \u{201C}\(url.lastPathComponent)\u{201D}"
            alert.informativeText = Storage.describe(error)
            alert.runModal()
            return
        }
        // Finish any pending autosave of the current project first.
        saveTask?.cancel()
        if projectURL != url { saveProjectNow() }
        project = p
        projectURL = url
        undoManager?.removeAllActions()
        selectedRackID = p.racks.first?.id
        selectedPlacementID = nil
        UserDefaults.standard.set(url.path, forKey: Storage.lastProjectKey)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        show("Opened \(url.deletingPathExtension().lastPathComponent)")
    }

    func saveProjectAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Storage.projectType]
        panel.nameFieldStringValue = projectURL?.deletingPathExtension().lastPathComponent ?? project.name
        panel.directoryURL = projectURL?.deletingLastPathComponent() ?? Storage.projectsDirectory
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.lowercased() != "rackbuilder" {
            url = url.appendingPathExtension("rackbuilder")
        }
        saveTask?.cancel()
        // Keep the old file up to date before branching off.
        if let old = projectURL, old != url { saveProjectNow() }
        // The window shows the project's name, so follow the new file name —
        // otherwise the copy looks identical to the original.
        let newName = url.deletingPathExtension().lastPathComponent
        if !newName.isEmpty { project.name = newName }
        projectURL = url
        saveProjectNow()
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        show("Saved as \(url.lastPathComponent)")
    }

    func revealProjectInFinder() {
        saveProjectNow()
        if let url = projectURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func exportLibrary() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Storage.libraryType]
        panel.nameFieldStringValue = "Gear Library"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Storage.save(LibraryFile(items: library), to: url); show("Exported \(library.count) items.") }
        catch { show("Export failed: \(error.localizedDescription)") }
    }

    /// Merges a shared library (e.g. from another tech on the team).
    func importLibrary() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Storage.libraryType, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try Storage.load(LibraryFile.self, from: url)
            var added = 0, updated = 0
            for item in file.items {
                if let i = library.firstIndex(where: { $0.id == item.id }) { library[i] = item; updated += 1 }
                else { library.append(item); added += 1 }
            }
            saveLibrary()
            show("Library import: \(added) added, \(updated) updated.")
        } catch {
            show("Couldn't import library: \(error.localizedDescription)")
        }
    }
}

/// Enables only folders and project files in the Open panel.
final class ProjectFileFilter: NSObject, NSOpenSavePanelDelegate {
    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return true }
        return ["rackbuilder", "json"].contains(url.pathExtension.lowercased())
    }
}
