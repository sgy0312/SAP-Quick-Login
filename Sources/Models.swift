import Foundation

enum SystemSortColumn: String, CaseIterable, Identifiable {
    case name
    case sid
    case client
    case server
    case user
    case language
    case password

    var id: String { rawValue }
}

enum AppLayout: String, Codable, CaseIterable, Identifiable {
    case compact
    case split

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: return "紧凑单列"
        case .split: return "SAP GUI 双栏"
        }
    }

    static var selectable: [AppLayout] { [.compact, .split] }
}

struct SAPSystem: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var sid: String
    var host: String
    var port: String
    var client: String
    var user: String
    var lang: String
    var systemName: String
    var group: String
    var keychainKey: String
    var routerHost: String? = nil
    var routerPort: String? = nil
    var isPasswordSaved: Bool = false
    var lastUsed: Date? = nil
    var isLocalCopy: Bool? = nil

    var server: String { "\(host):\(port)" }
    var routerServer: String? {
        guard let routerHost, !routerHost.isEmpty else { return nil }
        return "\(routerHost):\(routerPort?.isEmpty == false ? routerPort! : "3299")"
    }
    var displayUser: String { user.isEmpty ? "未设置用户" : user }
    var clientLabel: String { client.isEmpty ? "默认" : client }
    var sidClient: String { client.isEmpty ? sid : "\(sid)/\(client)" }
    var credentialKey: String {
        let idKey = keyComponent(id)
        let clientKey = keyComponent(client.isEmpty ? "default" : client)
        let userKey = keyComponent(user.isEmpty ? "default" : user)
        return "com.jt.sapquicklogin.\(idKey).\(clientKey).\(userKey)"
    }

    private func keyComponent(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
            .replacingOccurrences(of: "/", with: "-")
    }
    var searchBlob: String {
        [name, sid, host, port, user, group, systemName, routerHost ?? "", routerPort ?? ""]
            .joined(separator: " ")
            .lowercased()
    }
}

struct SystemGroup: Identifiable {
    let name: String
    let systems: [SAPSystem]
    var id: String { name }
}
