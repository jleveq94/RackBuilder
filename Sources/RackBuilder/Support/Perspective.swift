import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision

/// The four corners of a panel in a photo, as 0…1 fractions of the image
/// with the origin at the top-left (the way you see it on screen).
struct PanelCorners: Equatable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    static let `default` = PanelCorners(topLeft: CGPoint(x: 0.15, y: 0.35), topRight: CGPoint(x: 0.85, y: 0.35),
                                        bottomRight: CGPoint(x: 0.85, y: 0.65), bottomLeft: CGPoint(x: 0.15, y: 0.65))

    var all: [CGPoint] { [topLeft, topRight, bottomRight, bottomLeft] }

    subscript(i: Int) -> CGPoint {
        get { all[i] }
        set {
            switch i {
            case 0: topLeft = newValue
            case 1: topRight = newValue
            case 2: bottomRight = newValue
            default: bottomLeft = newValue
            }
        }
    }
}

enum Perspective {
    private static let context = CIContext()

    /// Warps the quadrilateral inside `corners` into a flat rectangle, so a
    /// panel photographed at an angle looks like it was shot straight on.
    static func straighten(_ data: Data, corners: PanelCorners) -> Data? {
        guard let cg = ImageTools.cgImage(data) else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        // Core Image measures from the bottom-left in pixels.
        func ci(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }

        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = CIImage(cgImage: cg)
        filter.topLeft = ci(corners.topLeft)
        filter.topRight = ci(corners.topRight)
        filter.bottomRight = ci(corners.bottomRight)
        filter.bottomLeft = ci(corners.bottomLeft)
        guard let output = filter.outputImage, output.extent.width >= 4, output.extent.height >= 4,
              let result = context.createCGImage(output, from: output.extent) else { return nil }
        return ImageTools.encode(result)
    }

    /// Uses Vision to find the most likely panel (a strongly rectangular,
    /// wide shape) so the handles start close to the right place.
    static func detectPanel(_ data: Data) -> PanelCorners? {
        guard let cg = ImageTools.cgImage(data) else { return nil }
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.05      // a 1U faceplate is very wide and short
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.15
        request.quadratureTolerance = 40        // allow strong perspective
        request.minimumConfidence = 0.3
        request.maximumObservations = 8
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        guard let results = request.results, !results.isEmpty else { return nil }

        // Prefer big, wide shapes: a front panel rather than a vent or a port.
        func area(_ r: VNRectangleObservation) -> CGFloat { r.boundingBox.width * r.boundingBox.height }
        func wideness(_ r: VNRectangleObservation) -> CGFloat {
            r.boundingBox.height > 0 ? min(r.boundingBox.width / r.boundingBox.height, 12) : 0
        }
        guard let best = results.max(by: { area($0) * wideness($0) < area($1) * wideness($1) }) else { return nil }

        // Vision uses a bottom-left origin; flip to top-left.
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        return PanelCorners(topLeft: flip(best.topLeft), topRight: flip(best.topRight),
                            bottomRight: flip(best.bottomRight), bottomLeft: flip(best.bottomLeft))
    }
}
