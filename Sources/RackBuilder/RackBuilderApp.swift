import SwiftUI
import AppKit
import RackCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched straight from `swift run` / Xcode as a package executable.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.saveProjectNow()
    }

    /// Double-clicking a .rackbuilder file in Finder (when built as a bundle).
    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { AppState.shared.openProject(at: url) }
    }
}

@main
struct RackBuilderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let state = AppState.shared

    var body: some Scene {
        Window("RackBuilder", id: "main") {
            MainView()
                .environment(state)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .defaultSize(width: 1500, height: 950)
        .commands { AppCommands(state: state) }

        Window("Gear Import Browser", id: "importer") {
            WebImportView()
                .environment(state)
                .frame(minWidth: 1000, minHeight: 650)
        }
        .defaultSize(width: 1350, height: 880)
    }
}

struct AppCommands: Commands {
    let state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Project") { state.newProject() }
                .keyboardShortcut("n")
            Button("Open Project…") { state.openProject() }
                .keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save") { state.saveProjectNow() }
                .keyboardShortcut("s")
            Button("Save As…") { state.saveProjectAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Show Project in Finder") { state.revealProjectInFinder() }
            Divider()
            Menu("Export") {
                Button("Rack Elevations (PDF)…") { Exporter.exportElevations(state.project, asPDF: true) }
                    .keyboardShortcut("e")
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
            }
        }
        CommandMenu("Gear") {
            Button("Import Gear From Web…") { openWindow(id: "importer") }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("New Gear Item…") { state.newLibraryGear() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Button("Refresh Project Gear From Library") { state.refreshProjectGearFromLibrary() }
            Button("Restore Starter Items") { state.restoreStarterItems() }
            Divider()
            Button("Export Library…") { state.exportLibrary() }
            Button("Import Library…") { state.importLibrary() }
        }
        CommandMenu("Rack") {
            Menu("Add Rack") {
                ForEach([4, 6, 8, 10, 12, 14, 16, 20, 24, 42], id: \.self) { u in
                    Button("\(u)U") { state.addRack(units: u) }
                }
            }
            Divider()
            Button("Previous Rack") { state.selectAdjacentRack(-1) }
                .keyboardShortcut("[")
            Button("Next Rack") { state.selectAdjacentRack(1) }
                .keyboardShortcut("]")
            Divider()
            Button("Show Front") { state.viewFace = .front; state.showBothFaces = false }
                .keyboardShortcut("1")
            Button("Show Rear") { state.viewFace = .rear; state.showBothFaces = false }
                .keyboardShortcut("2")
            Button("Show Front + Rear") { state.showBothFaces = true }
                .keyboardShortcut("3")
            Button("Zoom In") { state.zoom = min(2.5, state.zoom + 0.15) }
                .keyboardShortcut("+")
            Button("Zoom Out") { state.zoom = max(0.4, state.zoom - 0.15) }
                .keyboardShortcut("-")
            Divider()
            Button("Fill Empty Space With Blanks") {
                if let id = state.selectedRackID { state.fillWithBlanks(id) }
            }
            .disabled(state.selectedRackID == nil)
            Button("New Cable…") { state.newCable() }
                .keyboardShortcut("k", modifiers: [.command, .shift])
        }
    }
}
