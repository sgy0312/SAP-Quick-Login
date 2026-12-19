import SwiftUI
import AppKit

enum Theme {
    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = ShelfGlass.isDark(appearance) ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let window = adaptive(0xFBFCFE, 0x18212B)
    static let text = adaptive(0x192634, 0xF2F6FA)
    static let detail = adaptive(0x536476, 0xB7C7D7)
    static let searchBackground = adaptive(0xECF1F6, 0x2E3A47)
    static let line = adaptive(0xDFE6EE, 0x394551)
    static let selection = adaptive(0xE5F0FC, 0x203C57)
    static let selectedBadge = adaptive(0xD2E5FB, 0x304F6C)
    static let accent = adaptive(0x0759A5, 0x93CEFF)
    static let green = adaptive(0x14704B, 0x78E1B1)
    static let amber = adaptive(0x895100, 0xFFC878)
    static let error = adaptive(0xB32D32, 0xFF9F9F)
}

struct RowSelection: View {
    let selected: Bool

    var body: some View {
        if selected {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.selection)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.accent).frame(width: 3).padding(.vertical, 9)
                }
                .padding(.horizontal, 5).padding(.vertical, 1)
                .allowsHitTesting(false)
        }
    }
}
