import SwiftUI
import AppKit

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        if s.count != 6 { v = 0x3C3C3C }
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? NSColor.gray
        return String(format: "#%02X%02X%02X",
                      Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()),
                      Int((c.blueComponent * 255).rounded()))
    }
}

enum Fmt {
    static func num(_ v: Double?, digits: Int = 0, suffix: String = "") -> String {
        guard let v else { return "—" }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = digits
        f.minimumFractionDigits = 0
        return (f.string(from: NSNumber(value: v)) ?? "\(v)") + suffix
    }

    static func money(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD"))
    }

    /// Parses user text like "1,200" or "12.5" into an optional Double.
    static func parse(_ s: String) -> Double? {
        let t = s.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "$", with: "")
            .trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : Double(t)
    }

    static func text(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() ? String(Int(v)) : String(v)
    }
}
