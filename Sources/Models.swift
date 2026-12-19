import Foundation

enum SystemOrigin: String, Codable, CaseIterable, Hashable {
    case sapGUI
    case manual
    case duplicate
    case unknown

    var title: String {
        switch self {
        case .sapGUI: return "SAP GUI 导入"
        case .manual: return "手动新增"
        case .duplicate: return "本地副本"
        case .unknown: return "历史条目"
        }
    }

    var symbol: String {
        switch self {
        case .sapGUI: return "arrow.down.doc"
        case .manual: return "square.and.pencil"
        case .duplicate: return "doc.on.doc"
        case .unknown: return "questionmark.circle"
        }
    }
}

enum MCPDisplayState: Equatable {
    case notSynced
    case needsReview
    case needsCredential
    case waitingForDSH
    case syncing
    case loaded
    case unconfirmed
    case failed
    case testing
    case verified
    case testFailed

    var title: String {
        switch self {
        case .notSynced: return "MCP"
        case .needsReview: return "待确认"
        case .needsCredential: return "待补凭据"
        case .waitingForDSH: return "等待 DSH"
        case .syncing: return "同步中"
        case .loaded: return "DSH 已加载"
        case .unconfirmed: return "未确认"
        case .failed: return "同步失败"
        case .testing: return "测试中"
        case .verified: return "已验证"
        case .testFailed: return "测试失败"
        }
    }
}

struct MCPStatusSnapshot: Equatable {
    let revision: String
    let state: String
    let toolCount: Int?
    let lastError: String?
}

struct MCPTestResult: Codable, Equatable {
    let revision: String
    let success: Bool
    let stage: String
    let message: String
    let testedAt: Date
}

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
    var origin: SystemOrigin? = nil
    var missingFromLandscape: Bool? = nil

    var server: String { "\(host):\(port)" }
    var routerServer: String? {
        guard let routerHost, !routerHost.isEmpty else { return nil }
        return "\(routerHost):\(routerPort?.isEmpty == false ? routerPort! : "3299")"
    }
    var displayUser: String { user.isEmpty ? "未设置用户" : user }
    var clientLabel: String { client.isEmpty ? "默认" : client }
    var sidClient: String { client.isEmpty ? sid : "\(sid)/\(client)" }
    var displayOrigin: SystemOrigin {
        origin ?? (isLocalCopy == true ? .duplicate : .unknown)
    }
    var originLabel: String {
        displayOrigin.title
    }
    var originSymbol: String {
        displayOrigin.symbol
    }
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
