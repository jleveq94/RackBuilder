import SwiftUI
import AppKit
import UniformTypeIdentifiers
import RackCore

@MainActor
enum Exporter {
    static func saveText(_ text: String, name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            AppState.shared.show("Export failed: \(error.localizedDescription)")
        }
    }

    /// One sheet showing every rack front and rear with a device legend —
    /// handy for the install crew and for approvals.
    static func exportElevations(_ project: Project, asPDF: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(project.name) Elevations"
        panel.allowedContentTypes = [asPDF ? .pdf : .png]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let renderer = ImageRenderer(content: ElevationSheet(project: project))
        if asPDF {
            var ok = false
            renderer.render { size, draw in
                var box = CGRect(origin: .zero, size: size)
                guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
                ctx.beginPDFPage(nil)
                draw(ctx)
                ctx.endPDFPage()
                ctx.closePDF()
                ok = true
            }
            if !ok { AppState.shared.show("Couldn't create the PDF."); return }
        } else {
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]) else {
                AppState.shared.show("Couldn't render the image.")
                return
            }
            do { try png.write(to: url, options: .atomic) }
            catch { AppState.shared.show("Export failed: \(error.localizedDescription)"); return }
        }
        NSWorkspace.shared.open(url)
    }
}

struct ElevationSheet: View {
    let project: Project

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name).font(.largeTitle.bold())
                    if !project.venue.isEmpty { Text(project.venue).font(.title3) }
                }
                Spacer()
                Text(Date.now.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
            }
            ForEach(project.racks) { rack in
                HStack(alignment: .top, spacing: 36) {
                    RackElevation(rack: rack, project: project, face: .front, scale: 15,
                                  summary: PowerCalculator.summarize(rack: rack, project: project))
                    RackElevation(rack: rack, project: project, face: .rear, scale: 15)
                    RackLegend(rack: rack, project: project)
                }
                Divider()
            }
        }
        .padding(40)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }
}

struct RackLegend: View {
    let rack: Rack
    let project: Project

    var body: some View {
        let placements = rack.placements.sorted {
            $0.bottomU != $1.bottomU ? $0.bottomU > $1.bottomU : $0.column < $1.column
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("Devices").font(.headline)
            ForEach(placements) { p in
                let g = project.gear(id: p.gearID)
                let top = p.bottomU + (g?.rackUnits ?? 1) - 1
                let detail = legendDetail(p, g)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("U\(rack.displayNumber(forU: top))")
                        .font(.caption.monospacedDigit())
                        .frame(width: 34, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(project.displayName(of: p)).font(.callout)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !rack.notes.isEmpty {
                Text(rack.notes).font(.caption).padding(.top, 8)
            }
        }
        .frame(width: 300, alignment: .leading)
    }

    private func legendDetail(_ p: Placement, _ g: GearItem?) -> String {
        var parts: [String] = []
        let shown = project.displayName(of: p)
        if let g, g.displayName != shown { parts.append(g.displayName) }
        if let g, g.width != .full {
            parts.append("\(g.width.positionName(column: p.column)) \(g.width.shortLabel)")
        }
        if p.face == .rear { parts.append("rear rails") }
        parts.append("Circuit \(p.circuit)")
        if let w = g?.powerWatts { parts.append(Fmt.num(w, suffix: " W")) }
        return parts.joined(separator: " · ")
    }
}
