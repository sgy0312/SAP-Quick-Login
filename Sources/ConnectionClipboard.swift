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

    static func connectionString(for system: SAPSystem) -> String {
        var value = "conn="
        if let routerHost = system.routerHost, !routerHost.isEmpty {
            let routerPort = system.routerPort?.isEmpty == false ? system.routerPort! : "3299"
            value += "/H/\(routerHost)/S/\(routerPort)"
        }
        value += "/H/\(system.host)/S/\(system.port)"
        if !system.client.isEmpty {
            value += "&clnt=\(system.client)"
        }
        value += "&lang=\(system.lang)"
        value += "&systemName=\(system.client.isEmpty ? system.systemName : system.client)"
        return value
    }

    func copyConnection(_ system: SAPSystem) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(Self.connectionString(for: system), forType: .string)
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
