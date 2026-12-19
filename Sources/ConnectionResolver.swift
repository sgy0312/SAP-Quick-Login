import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

enum ConnectionPurpose {
    case copy
    case launch
    case mcp
}

struct ConnectionDraft {
    var name: String = ""
    var sid: String = ""
    var host: String = ""
    var port: String = "3200"
    var client: String = ""
    var user: String = ""
    var language: String = "EN"
    var systemName: String = ""
    var routerHost: String = ""
    var routerPort: String = "3299"

    init(system: SAPSystem) {
        name = system.name
        sid = system.sid
        host = system.host
        port = system.port
        client = system.client
        user = system.user
        language = system.lang
        systemName = system.systemName
        routerHost = system.routerHost ?? ""
        routerPort = system.routerPort ?? ""
    }

    init() {}
}

struct ResolvedConnection: Equatable {
    let name: String
    let sid: String
    let host: String
    let port: String
    let client: String
    let user: String
    let language: String
    let systemName: String
    let routerHost: String?
    let routerPort: String?

    var server: String { "\(host):\(port)" }
    var routerServer: String? {
        guard let routerHost else { return nil }
        return "\(routerHost):\(routerPort ?? "3299")"
    }
    var clientLabel: String { client.isEmpty ? "默认" : client }
    var sidClient: String { client.isEmpty ? sid : "\(sid)/\(client)" }
    var connectionMode: String { routerHost == nil ? "直接连接" : "经 SAProuter" }
}

enum ConnectionValidationError: LocalizedError, Equatable {
    case nameEmpty
    case sidEmpty
    case sidInvalid
    case hostEmpty
    case hostInvalid
    case rfcPortInvalid
    case clientMismatch
    case portInvalid
    case clientInvalid
    case userEmpty
    case userInvalid
    case languageInvalid
    case routerHostInvalid
    case routerPortInvalid
    case systemNameInvalid

    var errorDescription: String? {
        switch self {
        case .nameEmpty: return "显示名称不能为空。"
        case .sidEmpty: return "SID 不能为空。"
        case .sidInvalid: return "SID 请填三位字母或数字，例如 PRD、DEV。"
        case .hostEmpty: return "服务器地址不能为空。"
        case .hostInvalid: return "请填写主机名或 IP，端口单独填写。"
        case .rfcPortInvalid: return "经 SAProuter 同步时，SAP 实例端口需为 3200–3299。"
        case .clientMismatch: return "请使用系统中已设置的客户端编号。"
        case .portInvalid: return "端口必须是 1 到 65535 之间的数字。"
        case .clientInvalid: return "客户端请填三位数字，例如 800。"
        case .userEmpty: return "SAP 用户不能为空。"
        case .userInvalid: return "SAP 用户不能包含空格、&、=、斜杠、问号或井号。"
        case .languageInvalid: return "登录语言请填两位字母，例如 EN、ZH、DE。"
        case .routerHostInvalid: return "SAProuter 地址不能包含空格、斜杠、问号或 &。"
        case .routerPortInvalid: return "SAProuter 端口必须是 1 到 65535 之间的数字。"
        case .systemNameInvalid: return "连接串中的 systemName 不能包含 & 或斜杠。"
        }
    }
}

enum ConnectionResolver {
    static func resolveMCP(_ system: SAPSystem, client: String) throws -> ResolvedConnection {
        var draft = ConnectionDraft(system: system)
        let fixed = try normalizedClient(draft.client, allowEmpty: true)
        draft.client = try normalizedClient(client, allowEmpty: false)
        guard fixed.isEmpty || fixed == draft.client else { throw ConnectionValidationError.clientMismatch }
        return try resolve(draft, purpose: .mcp, allowEmptyUser: false)
    }

    static func resolve(
        _ draft: ConnectionDraft,
        purpose: ConnectionPurpose,
        allowEmptyUser: Bool = true
    ) throws -> ResolvedConnection {
        let name = try normalizedName(draft.name)
        let sid = try normalizedSID(draft.sid)
        let host = try normalizedHost(draft.host)
        let port = try normalizedPort(draft.port)
        let client = try normalizedClient(draft.client, allowEmpty: purpose != .mcp)
        let user = try normalizedUser(draft.user, allowEmpty: allowEmptyUser && purpose != .mcp)
        let language = try normalizedLanguage(draft.language)
        let router = try normalizedRouter(host: draft.routerHost, port: draft.routerPort)
        if purpose == .mcp, router.host != nil, !(3200...3299).contains(Int(port) ?? 0) {
            throw ConnectionValidationError.rfcPortInvalid
        }
        let systemName = try normalizedSystemName(draft.systemName, sid: sid)
        let connectionName: String
        switch purpose {
        case .copy:
            connectionName = client.isEmpty ? systemName : client
        case .launch, .mcp:
            connectionName = systemName
        }
        return ResolvedConnection(
            name: name,
            sid: sid,
            host: host,
            port: port,
            client: client,
            user: user,
            language: language,
            systemName: connectionName,
            routerHost: router.host,
            routerPort: router.port
        )
    }

    static func copyConnectionString(_ connection: ResolvedConnection) -> String {
        var value = "conn="
        if let routerHost = connection.routerHost {
            value += "/H/\(routerHost)/S/\(connection.routerPort ?? "3299")"
        }
        value += "/H/\(connection.host)/S/\(connection.port)"
        if !connection.client.isEmpty {
            value += "&clnt=\(connection.client)"
        }
        value += "&lang=\(connection.language)"
        value += "&systemName=\(connection.systemName)"
        return value
    }

    static func launchConnectionString(_ connection: ResolvedConnection, password: String) -> String {
        var value = "conn="
        if let routerHost = connection.routerHost {
            value += "/H/\(routerHost)/S/\(connection.routerPort ?? "3299")"
        }
        value += "/H/\(connection.host)/S/\(connection.port)"
        value += "&user=\(connection.user)&lang=\(connection.language)&systemName=\(connection.systemName)&expert=true"
        if !connection.client.isEmpty {
            value += "&clnt=\(connection.client)"
        }
        value += "&pass=\(password)"
        return value
    }

    static func normalizedName(_ value: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw ConnectionValidationError.nameEmpty }
        return result
    }

    static func normalizedSID(_ value: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !result.isEmpty else { throw ConnectionValidationError.sidEmpty }
        return result
    }

    static func validateNewSID(_ value: String) throws {
        let result = try normalizedSID(value)
        guard result.range(of: #"^[A-Z0-9]{3}$"#, options: .regularExpression) != nil else {
            throw ConnectionValidationError.sidInvalid
        }
    }

    static func normalizedHost(_ value: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw ConnectionValidationError.hostEmpty }
        var address = in6_addr()
        guard !containsForbidden(result), !result.contains("@"), !result.contains("="),
              !result.contains(":") || inet_pton(AF_INET6, result, &address) == 1 else { throw ConnectionValidationError.hostInvalid }
        return result
    }

    static func normalizedPort(_ value: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty, result.allSatisfy(\.isNumber), let number = Int(result),
              (1...65535).contains(number) else {
            throw ConnectionValidationError.portInvalid
        }
        return String(number)
    }

    static func normalizedClient(_ value: String, allowEmpty: Bool) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isEmpty {
            if allowEmpty { return "" }
            throw ConnectionValidationError.clientInvalid
        }
        guard result.utf8.count == 3, result.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw ConnectionValidationError.clientInvalid
        }
        return result
    }

    static func normalizedUser(_ value: String, allowEmpty: Bool) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.isEmpty {
            if allowEmpty { return "" }
            throw ConnectionValidationError.userEmpty
        }
        guard !containsForbidden(result), !result.contains("=") else { throw ConnectionValidationError.userInvalid }
        return result
    }

    static func normalizedLanguage(_ value: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let language = result.isEmpty ? "EN" : result
        guard language.range(of: #"^[A-Z]{2}$"#, options: .regularExpression) != nil else {
            throw ConnectionValidationError.languageInvalid
        }
        return language
    }

    static func normalizedRouter(host: String, port: String) throws -> (host: String?, port: String?) {
        let routerHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !routerHost.isEmpty else { return (nil, nil) }
        guard (try? normalizedHost(routerHost)) != nil, !routerHost.contains(":") else {
            throw ConnectionValidationError.routerHostInvalid
        }
        let routerPort = port.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let resolvedPort = try? normalizedPort(routerPort.isEmpty ? "3299" : routerPort) else {
            throw ConnectionValidationError.routerPortInvalid
        }
        return (routerHost, resolvedPort)
    }

    static func normalizedSystemName(_ value: String, sid: String) throws -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = result.isEmpty ? sid : result
        guard !name.contains("&"), !name.contains("/"), name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ConnectionValidationError.systemNameInvalid
        }
        return name
    }

    private static func containsForbidden(_ value: String) -> Bool {
        value.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\&?#").union(.whitespacesAndNewlines).union(.controlCharacters)) != nil
    }
}
