import SwiftUI
import AppKit

/// Drag four handles onto the corners of a panel that was photographed at an
/// angle; the result is flattened to a straight-on view.
struct StraightenSheet: View {
    let data: Data
    let onDone: (Data) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var corners = PanelCorners.default
    @State private var activeHandle: Int? = nil
    @State private var preview: NSImage? = nil
    @State private var message = "Drag the four handles onto the corners of the panel you want (include the rack ears if it has them)."
    @State private var didAutoDetect = false

    private let names = ["top-left", "top-right", "bottom-right", "bottom-left"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Straighten Photo").font(.title2.bold())
                Spacer()
                Button("Auto-Detect Panel") { autoDetect(announce: true) }
                    .help("Let the Mac find the panel's edges")
                Button("Reset Handles") {
                    corners = .default
                    refreshPreview()
                }
            }
            Text(message).font(.callout).foregroundStyle(.secondary)

            GeometryReader { geo in
                let img = NSImage(data: data)
                let fitted = fit(img?.size ?? CGSize(width: 1, height: 1), in: geo.size)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.04)
                    if let img {
                        Image(nsImage: img)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .offset(x: fitted.minX, y: fitted.minY)
                    }
                    outline(in: fitted)
                    ForEach(0..<4, id: \.self) { i in
                        handle(i, in: fitted)
                    }
                    if let i = activeHandle, let img {
                        loupe(img, point: corners[i], fitted: fitted)
                            .offset(x: corners[i].x < 0.5 ? geo.size.width - 150 : 10, y: 10)
                    }
                }
                .coordinateSpace(name: "canvas")
            }
            .frame(minHeight: 380)

            HStack(alignment: .center, spacing: 12) {
                Text("Result").font(.headline)
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor))
                    if let preview {
                        Image(nsImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(4)
                    } else {
                        Text("Adjust the handles to see the result").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(height: 90)
            }

            HStack {
                Text("Tip: for photos showing several sides, straighten just the front panel here, and the rear panel in the Rear well.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Straighten") {
                    if let out = Perspective.straighten(data, corners: corners) {
                        onDone(out)
                        dismiss()
                    } else {
                        NSSound.beep()
                        message = "Couldn't straighten with those corners. Make sure the handles go around the panel in order."
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 1050, height: 780)
        .onAppear {
            if !didAutoDetect {
                didAutoDetect = true
                autoDetect(announce: false)
            }
        }
    }

    // MARK: Pieces

    private func point(_ p: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(x: fitted.minX + p.x * fitted.width, y: fitted.minY + p.y * fitted.height)
    }

    private func outline(in fitted: CGRect) -> some View {
        let pts = corners.all.map { point($0, in: fitted) }
        return ZStack {
            Path { path in
                path.addLines(pts)
                path.closeSubpath()
            }
            .fill(Color.accentColor.opacity(0.12))
            Path { path in
                path.addLines(pts)
                path.closeSubpath()
            }
            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 3]))
        }
        .allowsHitTesting(false)
    }

    private func handle(_ i: Int, in fitted: CGRect) -> some View {
        let p = point(corners[i], in: fitted)
        return ZStack {
            Circle().fill(Color.white).frame(width: 22, height: 22)
            Circle().stroke(Color.accentColor, lineWidth: 3).frame(width: 22, height: 22)
            Circle().fill(Color.accentColor).frame(width: 6, height: 6)
        }
        .shadow(radius: 2)
        .contentShape(Circle().inset(by: -8))
        .position(p)
        .help("Drag to the \(names[i]) corner of the panel")
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("canvas"))
                .onChanged { v in
                    activeHandle = i
                    guard fitted.width > 0, fitted.height > 0 else { return }
                    let x = (v.location.x - fitted.minX) / fitted.width
                    let y = (v.location.y - fitted.minY) / fitted.height
                    corners[i] = CGPoint(x: min(max(x, 0), 1), y: min(max(y, 0), 1))
                }
                .onEnded { _ in
                    activeHandle = nil
                    refreshPreview()
                }
        )
    }

    /// 4× magnifier so corners can be placed precisely.
    private func loupe(_ img: NSImage, point p: CGPoint, fitted: CGRect) -> some View {
        let zoom: CGFloat = 4
        let size: CGFloat = 140
        let w = fitted.width * zoom, h = fitted.height * zoom
        return ZStack {
            Image(nsImage: img)
                .resizable()
                .frame(width: w, height: h)
                .offset(x: size / 2 - p.x * w, y: size / 2 - p.y * h)
                .frame(width: size, height: size, alignment: .topLeading)
                .clipped()
            Rectangle().fill(Color.red).frame(width: 1, height: size)
            Rectangle().fill(Color.red).frame(width: size, height: 1)
        }
        .frame(width: size, height: size)
        .background(Color.white)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.accentColor, lineWidth: 3))
        .shadow(radius: 6)
        .allowsHitTesting(false)
    }

    // MARK: Actions

    private func autoDetect(announce: Bool) {
        if let found = Perspective.detectPanel(data) {
            corners = found
            message = "Found a panel. Check that the handles sit on its corners, adjust if needed, then click Straighten."
        } else if announce {
            NSSound.beep()
            message = "Couldn't find the panel automatically. Drag the four handles onto its corners."
        }
        refreshPreview()
    }

    private func refreshPreview() {
        preview = Perspective.straighten(data, corners: corners).flatMap { NSImage(data: $0) }
    }

    private func fit(_ image: CGSize, in box: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let s = min(box.width / image.width, box.height / image.height)
        let w = image.width * s, h = image.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }
}
