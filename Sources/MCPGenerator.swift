import AppKit
import CryptoKit
import Darwin
import Foundation

struct MCPSource: Codable, Equatable {
    let host: String
    let port: String
    let client: String
    let user: String
    let routerHost: String
    let routerPort: String

    init(_ system: SAPSystem) {
        host = system.host
        port = system.port
        client = system.client
        user = system.user
        routerHost = system.routerHost ?? ""
        routerPort = system.routerPort ?? ""
    }
}

struct MCPConnection: Codable, Equatable {
    let systemID: String
    let source: MCPSource
    var revision: String
    let name: String
    let url: String
    let client: String
    let language: String
    var requestedAt: Double? = nil
    var sid: String? = nil

    func matches(_ system: SAPSystem) -> Bool {
        systemID == system.id && source == MCPSource(system) && language == system.lang
            && (sid == nil || sid == system.sid) && (system.client.isEmpty || client == system.client)
    }

    func syncState(online: Bool, snapshot: MCPStatusSnapshot?, now: TimeInterval) -> MCPDisplayState {
        guard online else { return .waitingForDSH }
        if let snapshot, snapshot.revision == revision {
            switch snapshot.state {
            case "connected": return .loaded
            case "failed": return .failed
            case "credential": return .needsCredential
            default: break
            }
        }
        guard let requestedAt, (0..<45).contains(now - requestedAt) else { return .unconfirmed }
        return .syncing
    }

    init(system: SAPSystem, url: URL, client: String, existingName: String? = nil) {
        systemID = system.id
        self.sid = system.sid
        source = MCPSource(system)
        revision = UUID().uuidString
        let sidBytes = system.sid.uppercased().utf8.filter { (48...57).contains($0) || (65...90).contains($0) }
        let sid = String(decoding: sidBytes.prefix(6), as: UTF8.self)
        let suffix = Self.key(for: system.id).suffix(16)
        name = existingName ?? "QL_\(sid.isEmpty ? "SAP" : sid)_\(client)_\(suffix)"
        self.url = url.absoluteString
        self.client = client
        language = system.lang
        requestedAt = Date().timeIntervalSince1970
    }

    var key: String { Self.key(for: systemID) }
    var passwordVariable: String { "SAP_QL_PASSWORD_" + key.dropFirst(3).uppercased() }

    static func key(for systemID: String) -> String {
        let digest = SHA256.hash(data: Data(systemID.utf8))
        return "QL_" + digest.prefix(12).map { String(format: "%02x", Int($0)) }.joined()
    }

    static func suggestedURL(for system: SAPSystem) -> String {
        guard let port = Int(system.port), (3200...3299).contains(port) else { return "" }
        var url = URLComponents()
        url.scheme = "https"
        url.host = system.host
        url.port = 44300 + port - 3200
        return url.string ?? ""
    }

    static func validatedURL(_ input: String) -> URL? {
        guard let parts = URLComponents(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        return parts.url
    }

    static func validClient(_ client: String) -> Bool {
        client.utf8.count == 3 && client.utf8.allSatisfy { (48...57).contains($0) }
    }

    func environment(rfcLibrary: String?) throws -> [String: String] {
        guard Self.validatedURL(url) != nil, Self.validClient(client) else { throw MCPSyncError.invalidConnection }
        var entry: [String: Any] = [
            "url": url,
            "client": client,
            "language": language,
            "authType": "basic",
            "user": source.user,
            "password": "${env:\(passwordVariable)}",
            "default": true,
            "policy": ["readOnly": true, "allowDataPreview": false, "allowFreeSql": false]
        ]
        if !source.routerHost.isEmpty {
            guard let guiPort = Int(source.port), (3200...3299).contains(guiPort),
                  let port = Int(source.routerPort.isEmpty ? "3299" : source.routerPort), (1...65535).contains(port),
                  !source.routerHost.contains(where: { $0.isWhitespace || "/&".contains($0) }) else {
                throw MCPSyncError.invalidRouter
            }
            guard let rfcLibrary else { throw MCPSyncError.missingRFC }
            entry["transport"] = "rfc"
            entry["rfc"] = [
                "ashost": source.host,
                "sysnr": String(format: "%02d", guiPort - 3200),
                "saprouter": "/H/\(source.routerHost)/S/\(port)",
                "sdkPath": rfcLibrary
            ]
        }
        let json = try JSONSerialization.data(withJSONObject: [name: entry])
        return [
            "SAP_SYSTEMS": String(decoding: json, as: UTF8.self),
            "MCP_TOOLSETS": "focused",
            "MCP_HTTP_PORT": "0",
            "MCP_READ_ONLY": "1"
        ]
    }
}

struct MCPBridgeFiles {
    struct Status: Decodable {
        struct Entry: Decodable {
            let revision: String
            let state: String
            let toolCount: Int?
            let lastError: String?
        }
        let updatedAt: TimeInterval
        let entries: [String: Entry]
    }

    let appDirectory: URL

    static var local: Self {
        Self(appDirectory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/SAPQuickLogin", isDirectory: true))
    }

    private var directory: URL { appDirectory.appendingPathComponent("DSH-MCP", isDirectory: true) }
    private var connectionsURL: URL { directory.appendingPathComponent("connections.json") }

    func connections() throws -> [String: MCPConnection] {
        do {
            return try JSONDecoder().decode([String: MCPConnection].self, from: Data(contentsOf: connectionsURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
    }

    func save(_ connections: [String: MCPConnection]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(connections).write(to: connectionsURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: connectionsURL.path)
    }

    func reportStartup(_ state: String, for connection: MCPConnection) {
        let file = directory.appendingPathComponent("\(connection.key).startup.json")
        if let data = try? JSONEncoder().encode(["revision": connection.revision, "state": state]) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func status() -> Status? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("status.json")),
              let status = try? JSONDecoder().decode(Status.self, from: data),
              (-2..<6).contains(Date().timeIntervalSince1970 - status.updatedAt) else { return nil }
        return status
    }
}

enum MCPSyncError: LocalizedError {
    case invalidConnection, invalidRouter, missingRFC, missingUser, needsReview, needsPassword, missingRuntime

    var errorDescription: String? {
        switch self {
        case .invalidConnection: return "请输入 HTTPS 地址和三位客户端编号。"
        case .invalidRouter: return "请检查 SAProuter 地址、端口和 SAP 实例端口。"
        case .missingRFC: return "找不到 SAP NetWeaver RFC 库，请检查 SAP GUI for Java 的安装。"
        case .missingUser: return "请先为这个系统设置 SAP 用户。"
        case .needsReview: return "系统连接已变更，请重新确认同步设置。"
        case .needsPassword: return "请先为这个系统保存密码，并确认密码库已解锁。"
        case .missingRuntime: return "找不到 DSH 的 Node 或 ABAP ADT MCP。"
        }
    }
}

@MainActor
final class MCPForm: ObservableObject, Identifiable {
    let system: SAPSystem
    @Published var url: String
    @Published var client: String
    @Published var error: String?

    init(system: SAPSystem, previous: MCPConnection?) {
        self.system = system
        let sameHost = previous?.source.host == system.host && previous?.source.port == system.port
        url = (sameHost ? previous?.url : nil) ?? MCPConnection.suggestedURL(for: system)
        client = system.client.isEmpty ? previous?.client ?? "" : system.client
    }
}

@MainActor
enum MCPLauncher {
    static var rfcLibrary: String? {
        let library = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.sap.platin")?
            .appendingPathComponent("Contents/Resources/bin/unicode/libsapnwrfc.dylib").path
        guard let library, FileManager.default.isReadableFile(atPath: library) else { return nil }
        return library
    }

    /// A Node that can load the optional koffi native module. The Node bundled
    /// with DSH is hardened and refuses ad-hoc signed native modules, so prefer
    /// a system Node first and keep the DSH runtime only as a fallback for
    /// non-RFC connections.
    static var nodeExecutable: String? {
        let candidates = ["/usr/local/bin/node", "/opt/homebrew/bin/node"]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return path
        }
        let fallback = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".dsh/dsh-runtimes/dsh-primary-runtime/dependencies/node/bin/node").path
        return FileManager.default.isExecutableFile(atPath: fallback) ? fallback : nil
    }

    /// Module path that contains koffi for the RFC transport.
    static var nodeModulePath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent(".abap-adt-mcp/qc300-runtime/node_modules").path,
            home.appendingPathComponent(".dsh/mcp/abap-adt-mcp/node_modules").path
        ]
        let existing = candidates.filter { FileManager.default.fileExists(atPath: $0) }
        return existing.isEmpty ? nil : existing.joined(separator: ":")
    }

    static var mcpServerPath: String? {
        let dsh = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".dsh")
        let path = dsh.appendingPathComponent("mcp/abap-adt-mcp/node_modules/abap-adt-mcp/dist/index.js").path
        return FileManager.default.isReadableFile(atPath: path) ? path : nil
    }

    static func serve(key: String, revision: String, files: MCPBridgeFiles = .local) throws {
        guard let connection = try files.connections()[key], connection.key == key, connection.revision == revision else {
            throw MCPSyncError.needsReview
        }
        let data = try Data(contentsOf: files.appDirectory.appendingPathComponent("systems.json"))
        guard let system = try JSONDecoder().decode([SAPSystem].self, from: data).first(where: { $0.id == connection.systemID }),
              connection.matches(system) else { throw MCPSyncError.needsReview }
        _ = try ConnectionResolver.resolveMCP(system, client: connection.client)
        files.reportStartup("starting", for: connection)
        let settings = try connection.environment(rfcLibrary: connection.source.routerHost.isEmpty ? nil : rfcLibrary)
        let vaultURL = files.appDirectory.appendingPathComponent("vault.json")
        guard let password = PasswordVault.forMCP(at: vaultURL).password(for: system), !password.isEmpty, !password.utf8.contains(0) else {
            files.reportStartup("credential", for: connection)
            throw MCPSyncError.needsPassword
        }

        guard let node = nodeExecutable, let server = mcpServerPath else {
            throw MCPSyncError.missingRuntime
        }
        var environment = settings
        unsetenv("SAP_SYSTEMS_FILE")
        if let nodeModulePath {
            environment["NODE_PATH"] = nodeModulePath
        }
        for (name, value) in environment.merging([connection.passwordVariable: password], uniquingKeysWith: { _, new in new }) {
            guard setenv(name, value, 1) == 0 else { throw MCPSyncError.missingRuntime }
        }
        // Replace this process so DSH controls the server's stdio and termination directly.
        var arguments = [strdup(node), strdup(server), nil]
        defer { arguments.forEach { free($0) } }
        _ = arguments.withUnsafeMutableBufferPointer { execv(node, $0.baseAddress!) }
        throw MCPSyncError.missingRuntime
    }
}
