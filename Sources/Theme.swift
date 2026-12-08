import SwiftUI
import AppKit

enum Theme {
    static let accent = Color(red: 10.0 / 255.0, green: 110.0 / 255.0, blue: 209.0 / 255.0)
    static let accentPressed = Color(red: 8.0 / 255.0, green: 94.0 / 255.0, blue: 180.0 / 255.0)
    static let green = Color(red: 46.0 / 255.0, green: 155.0 / 255.0, blue: 79.0 / 255.0)
    static let amber = Color(red: 189.0 / 255.0, green: 107.0 / 255.0, blue: 18.0 / 255.0)
    static let window = Color(nsColor: .windowBackgroundColor)
    static let sidebar = Color(nsColor: .underPageBackgroundColor)
    static let searchBackground = Color.primary.opacity(0.055)
    static let line = Color.primary.opacity(0.08)
    static let selectedText = Color.white
}
