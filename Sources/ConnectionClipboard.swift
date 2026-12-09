import AppKit

@MainActor
final class ConnectionClipboard: NSObject {
    static let shared = ConnectionClipboard(pasteboard: .general)

    private let pasteboard: NSPasteboard
    private var passwordChangeCount: Int?
    private var clearTask: Task<Void, Never>?

    init(pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(clearPassword),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    func copyConnection(_ system: SAPSystem) -> Bool {
        var lines = [
            "系统名称：\(system.name)",
            "SID：\(system.sid)",
            "服务器：\(system.server)",
            "客户端：\(system.clientLabel)",
            "登录语言：\(system.lang)",
            "SAP 用户：\(system.displayUser)"
        ]
        if let router = system.routerServer {
            lines.append("SAProuter：\(router)")
        }
        pasteboard.clearContents()
        return pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }

    func copyPassword(_ password: String) -> Bool {
        guard !password.isEmpty else { return false }
        let item = NSPasteboardItem()
        guard item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")),
              item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              item.setString(password, forType: .string) else { return false }

        let changeCount = pasteboard.prepareForNewContents(with: .currentHostOnly)
        guard pasteboard.writeObjects([item]), pasteboard.changeCount == changeCount else { return false }

        passwordChangeCount = changeCount
        let expiresAt = ContinuousClock.now.advanced(by: .seconds(30))
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(until: expiresAt, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.clearPassword()
        }
        return true
    }

    @objc private func clearPassword() {
        defer {
            passwordChangeCount = nil
            clearTask?.cancel()
            clearTask = nil
        }
        if let passwordChangeCount, pasteboard.changeCount == passwordChangeCount {
            pasteboard.clearContents()
        }
    }
}
