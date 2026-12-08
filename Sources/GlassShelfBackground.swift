import SwiftUI
import AppKit

struct GlassShelfBackground: NSViewRepresentable {
    var cornerRadius: CGFloat = 18

    func makeNSView(context: Context) -> ShelfGlassBackground {
        let view = ShelfGlassBackground(frame: .zero)
        view.glassCornerRadius = cornerRadius
        view.autoresizingMask = [.width, .height]
        return view
    }

    func updateNSView(_ nsView: ShelfGlassBackground, context: Context) {
        nsView.glassCornerRadius = cornerRadius
    }
}
