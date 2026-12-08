import AppKit
import SwiftUI

@MainActor
final class MenuBarEditWindowController: NSWindowController, NSWindowDelegate {
    static let shared = MenuBarEditWindowController()

    private var currentSystem: SAPSystem?

    private init() {
        super.init(window: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show(system: SAPSystem, store: SystemStore) {
        close()

        store.beginEditing(system)
        currentSystem = system

        let view = MenuBarEditView(system: system) { [weak self] in
            self?.close()
        }
        .environmentObject(store)
        .frame(width: 380, height: 470)

        let hosting = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: hosting)
        window.title = "修改系统"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(NSSize(width: 380, height: 470))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    override func close() {
        window?.close()
        window = nil
        currentSystem = nil
        super.close()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        currentSystem = nil
    }
}
