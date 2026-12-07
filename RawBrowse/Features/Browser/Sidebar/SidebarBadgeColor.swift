import AppKit
import SwiftUI

/// Color of the "up to date" CLIP badge and the inherited-index checkmark in
/// the sidebar, chosen in Settings and stored as a hex string in user defaults.
enum SidebarBadgeColor {
    static let storageKey = "sidebarIndexBadgeColor"
    /// Dark green that reads well on both light and dark sidebars.
    static let defaultHex = "#1E7B34"

    static func color(fromHex hex: String) -> Color {
        Color(nsColor: nsColor(fromHex: hex) ?? nsColor(fromHex: defaultHex)!)
    }

    static func hex(from color: Color) -> String {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return defaultHex }
        func byte(_ component: CGFloat) -> Int {
            Int((min(max(component, 0), 1) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }

    private static func nsColor(fromHex hex: String) -> NSColor? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1,
        )
    }
}
