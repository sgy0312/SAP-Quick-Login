import AppKit
import SwiftUI

/// Routes launcher keys (⌘K, ↑, ↓, Return, Esc) for one host window, including
/// while the search field is the first responder. Only the key window matching
/// the view is handled, so sheets, menus and other windows keep native behavior.
final class WindowKeyController: ObservableObject {
    weak var window: NSWindow?
    var isActive = false
    var onFocusSearch: (() -> Void)?
    var onMove: ((Int) -> Bool)?
    var onReturn: (() -> Bool)?
    var onEscape: (() -> Bool)?

    private var monitor: Any?

    deinit {
        remove()
    }

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handle(event) ?? event
        }
    }

    func remove() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard isActive,
              let window,
              event.window === window,
              window.isKeyWindow,
              window.attachedSheet == nil else { return event }
        // Let the input method finish composing text before handling shortcuts.
        if let editor = window.firstResponder as? NSTextView, editor.hasMarkedText() {
            return event
        }

        let modifiers = event.modifierFlags.intersection([.command, .option, .control])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "k" {
            onFocusSearch?()
            return nil
        }
        guard modifiers.isEmpty else { return event }

        switch event.keyCode {
        case 126: // ↑
            return (onMove?(-1) ?? false) ? nil : event
        case 125: // ↓
            return (onMove?(1) ?? false) ? nil : event
        case 53: // Esc
            return (onEscape?() ?? false) ? nil : event
        case 36, 76: // Return, keypad Enter
            // The search field submits through SwiftUI; don't fire twice.
            if window.firstResponder is NSTextView { return event }
            return (onReturn?() ?? false) ? nil : event
        default:
            return event
        }
    }
}

struct WindowKeyNavigation: ViewModifier {
    let isActive: Bool
    let onFocusSearch: () -> Void
    let onMove: (Int) -> Bool
    let onReturn: () -> Bool
    let onEscape: () -> Bool

    @StateObject private var controller = WindowKeyController()

    func body(content: Content) -> some View {
        content
            .background(WindowAccessor { controller.window = $0 })
            .onAppear {
                controller.onFocusSearch = onFocusSearch
                controller.onMove = onMove
                controller.onReturn = onReturn
                controller.onEscape = onEscape
                controller.isActive = isActive
                controller.install()
            }
            .onChange(of: isActive) { _, active in
                controller.isActive = active
            }
            .onDisappear {
                controller.remove()
            }
    }
}
