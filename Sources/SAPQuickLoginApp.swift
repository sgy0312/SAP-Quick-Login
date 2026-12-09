import SwiftUI
import AppKit

@main
struct SAPQuickLoginApp: App {
    private let store = SystemStore.shared

    private var menuBarIcon: NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        guard let base = NSImage(systemSymbolName: "key.horizontal.fill", accessibilityDescription: "SAP 快捷登录")?
            .withSymbolConfiguration(configuration) else {
            return NSImage(systemSymbolName: "key.fill", accessibilityDescription: "SAP 快捷登录")!
        }
        let flipped = NSImage(size: base.size)
        flipped.lockFocus()
        if let context = NSGraphicsContext.current?.cgContext {
            context.translateBy(x: base.size.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        base.draw(in: NSRect(origin: .zero, size: base.size), from: .zero, operation: .sourceOver, fraction: 1)
        flipped.unlockFocus()
        flipped.isTemplate = true
        return flipped
    }

    var body: some Scene {
        WindowGroup("SAP 快捷登录", id: "main") {
            MainWindowView()
                .environmentObject(store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 720, height: 620)
        .defaultLaunchBehavior(.suppressed)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(store)
        } label: {
            Image(nsImage: menuBarIcon)
        }
        .menuBarExtraStyle(.window)
    }
}
