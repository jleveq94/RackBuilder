import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Loading, normalizing, trimming and cropping gear photos.
enum ImageTools {

    // MARK: Decode / encode

    static func cgImage(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    static func hasAlpha(_ cg: CGImage) -> Bool {
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }

    static func encode(_ cg: CGImage) -> Data? {
        let out = NSMutableData()
        let type = (hasAlpha(cg) ? UTType.png : UTType.jpeg).identifier as CFString
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type, 1, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(dest, cg, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    /// Decodes any supported format (JPEG, PNG, WebP, AVIF, TIFF, HEIC…),
    /// downsizes huge images, and re-encodes compactly for storage.
    static func normalize(_ data: Data, maxWidth: Int = 2000) -> Data? {
        guard let cg = cgImage(data) else { return nil }
        if cg.width <= maxWidth { return encode(cg) }
        let scale = Double(maxWidth) / Double(cg.width)
        let w = maxWidth
        let h = max(1, Int(Double(cg.height) * scale))
        let alpha = hasAlpha(cg)
        let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return encode(cg) }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let scaled = ctx.makeImage() else { return encode(cg) }
        return encode(scaled)
    }

    // MARK: Trim / crop / rotate

    /// Removes uniform background margins (white studio backdrops or
    /// transparency) so the faceplate fills its rack slot.
    static func autoTrim(_ data: Data, tolerance: Int = 28) -> Data? {
        guard let cg = cgImage(data) else { return nil }
        let w = cg.width, h = cg.height
        guard w > 2, h > 2,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)

        func pixel(_ x: Int, _ y: Int) -> (Int, Int, Int, Int) {
            let i = (y * w + x) * 4
            return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]), Int(px[i + 3]))
        }
        // Background = average of the four corners.
        let corners = [pixel(0, 0), pixel(w - 1, 0), pixel(0, h - 1), pixel(w - 1, h - 1)]
        let bg = (corners.map { $0.0 }.reduce(0, +) / 4, corners.map { $0.1 }.reduce(0, +) / 4,
                  corners.map { $0.2 }.reduce(0, +) / 4, corners.map { $0.3 }.reduce(0, +) / 4)

        func isBackground(_ p: (Int, Int, Int, Int)) -> Bool {
            if p.3 < 16 { return true }
            if bg.3 < 16 { return false }
            return abs(p.0 - bg.0) <= tolerance && abs(p.1 - bg.1) <= tolerance && abs(p.2 - bg.2) <= tolerance
        }

        var minX = w, minY = h, maxX = -1, maxY = -1
        for y in 0..<h {
            for x in 0..<w where !isBackground(pixel(x, y)) {
                if x < minX { minX = x }
                if x > maxX { maxX = x }
                if y < minY { minY = y }
                if y > maxY { maxY = y }
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        // Buffer rows run top-to-bottom, matching CGImage.cropping coordinates.
        let rect = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        guard let cropped = cg.cropping(to: rect) else { return nil }
        return encode(cropped)
    }

    /// Crops to a rect expressed in 0…1 fractions of the image, origin top-left.
    static func crop(_ data: Data, to normalized: CGRect) -> Data? {
        guard let cg = cgImage(data) else { return nil }
        let r = CGRect(x: normalized.minX * CGFloat(cg.width), y: normalized.minY * CGFloat(cg.height),
                       width: normalized.width * CGFloat(cg.width), height: normalized.height * CGFloat(cg.height))
            .integral
        guard r.width >= 4, r.height >= 4, let cropped = cg.cropping(to: r) else { return nil }
        return encode(cropped)
    }

    /// Rotates 90° clockwise (for product photos shot vertically).
    static func rotateClockwise(_ data: Data) -> Data? {
        guard let cg = cgImage(data) else { return nil }
        let w = cg.height, h = cg.width
        let info = hasAlpha(cg) ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.rotate(by: -.pi / 2)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return ctx.makeImage().flatMap(encode)
    }

    // MARK: Sources

    static func fromPasteboard() -> Data? {
        let pb = NSPasteboard.general
        for type in [NSPasteboard.PasteboardType.png, .tiff, NSPasteboard.PasteboardType("public.jpeg")] {
            if let d = pb.data(forType: type), let n = normalize(d) { return n }
        }
        if let image = NSImage(pasteboard: pb), let tiff = image.tiffRepresentation { return normalize(tiff) }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL],
           let url = urls.first, url.isFileURL, let d = try? Data(contentsOf: url) {
            return normalize(d)
        }
        return nil
    }

    @MainActor
    static func chooseFile() -> Data? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a front or rear panel photo"
        guard panel.runModal() == .OK, let url = panel.url, let d = try? Data(contentsOf: url) else { return nil }
        return normalize(d)
    }

    static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static func download(_ url: URL, referer: URL? = nil) async -> Data? {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("image/avif,image/webp,image/png,image/jpeg,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let referer { req.setValue(referer.absoluteString, forHTTPHeaderField: "Referer") }
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return normalize(data)
    }

    /// Handles images dragged from Finder, Safari, the built-in browser, Photos…
    static func load(from providers: [NSItemProvider], completion: @escaping @MainActor (Data?) -> Void) {
        guard let provider = providers.first else { return }
        func finish(_ d: Data?) { Task { @MainActor in completion(d) } }

        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let d = item as? Data { url = URL(dataRepresentation: d, relativeTo: nil) }
                else if let u = item as? URL { url = u }
                finish(url.flatMap { try? Data(contentsOf: $0) }.flatMap { normalize($0) })
            }
        } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                finish(data.flatMap { normalize($0) })
            }
        } else if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { finish(nil); return }
                Task { finish(await download(url)) }
            }
        } else {
            finish(nil)
        }
    }
}

/// Avoids re-decoding JPEG/PNG data on every SwiftUI redraw.
@MainActor
enum ImageCache {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ data: Data?, key: String) -> NSImage? {
        guard let data else { return nil }
        let k = "\(key)-\(data.count)-\(data.hashValue)" as NSString
        if let hit = cache.object(forKey: k) { return hit }
        guard let img = NSImage(data: data) else { return nil }
        cache.setObject(img, forKey: k)
        return img
    }
}
