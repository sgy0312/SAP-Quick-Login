import Foundation

struct GeneratedMCPConfig {
    let key: String
    let systemsJSON: String
    let yamlSnippet: String
    let systemsFileURL: URL
    let yamlFileURL: URL
    let profileURL: URL
}

enum MCPGeneratorError: LocalizedError {
    case missingUser
    case invalidPort

    var errorDescription: String? {
        switch self {
        case .missingUser: return "这个系统还没有设置 SAP 用户，无法生成 ADT MCP 配置。"
        case .invalidPort: return "服务器端口不是有效的 SAP 实例端口。"
        }
    }
}

enum MCPGenerator {
    static func generate(for system: SAPSystem) throws -> GeneratedMCPConfig {
        guard !system.user.isEmpty else { throw MCPGeneratorError.missingUser }

        let guiPort = Int(system.port) ?? 3200
        guard guiPort >= 3200 else { throw MCPGeneratorError.invalidPort }
        let instance = max(0, min(99, guiPort - 3200))
        let adtPort = guiPort >= 40000 ? guiPort : 44300 + instance
        let client = system.client.isEmpty ? "000" : system.client
        let key = makeKey(system: system, client: client)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let directory = "\(home)/.abap-adt-mcp"
        let systemsFile = "\(directory)/systems.quicklogin.\(key).json"
        let yamlFile = "\(directory)/quicklogin/\(key).yml"
        let profile = "\(home)/.dsh/profiles/desktop/cordis.patch.yml"
        let node = "\(home)/.dsh/dsh-runtimes/dsh-primary-runtime/dependencies/node/bin/node"
        let mcpJS = "\(home)/.dsh/mcp/abap-adt-mcp/node_modules/abap-adt-mcp/dist/index.js"

        var entry: [String: Any] = [
            "url": "https://\(system.host):\(adtPort)",
            "client": client,
            "language": system.lang,
            "authType": "basic",
            "user": system.user,
            "password": "${env:SAP_QL_PASSWORD}",
            "insecureTls": true,
            "default": true,
            "policy": [
                "allowedPackages": ["Z*", "$*"],
                "readOnly": true,
                "allowDataPreview": true,
                "allowFreeSql": true
            ]
        ]

        if let routerHost = system.routerHost, !routerHost.isEmpty {
            let routerPort = system.routerPort?.isEmpty == false ? system.routerPort! : "3299"
            entry["transport"] = "rfc"
            entry["rfc"] = [
                "ashost": system.host,
                "sysnr": String(format: "%02d", instance),
                "saprouter": "/H/\(routerHost)/S/\(routerPort)",
                "sdkPath": "/Applications/SAP Clients/SAPGUI 8.10rev15/SAPGUI 8.10rev15.app/Contents/Resources/bin/unicode/libsapnwrfc.dylib"
            ]
        }

        let data = try JSONSerialization.data(withJSONObject: [key: entry], options: [.prettyPrinted, .sortedKeys])
        guard let systemsJSON = String(data: data, encoding: .utf8) else {
            throw MCPGeneratorError.invalidPort
        }

        let yamlSnippet = """
        # BEGIN MCP-QUICKLOGIN \(key)
        - insert:
            - id: unified-mcp-quicklogin-\(key.lowercased())
              name: "@deepseek-ai/dsh-mcp-client"
              config:
                serverName: \(key)
                toolCallTimeoutMs: 180000
                startupTimeoutMs: 30000
                failOnStartupError: true
                reconnect:
                  enabled: true
                  initialDelayMs: 500
                  maxDelayMs: 30000
                  maxAttempts: 1
                transport: stdio
                command: \(node)
                args:
                  - \(mcpJS)
                env:
                  SAP_SYSTEMS_FILE: \(systemsFile)
                  MCP_TOOLSETS: focused
                cwd: ""
        # END MCP-QUICKLOGIN \(key)
        """

        return GeneratedMCPConfig(
            key: key,
            systemsJSON: systemsJSON,
            yamlSnippet: yamlSnippet,
            systemsFileURL: URL(fileURLWithPath: systemsFile),
            yamlFileURL: URL(fileURLWithPath: yamlFile),
            profileURL: URL(fileURLWithPath: profile)
        )
    }

    private static func makeKey(system: SAPSystem, client: String) -> String {
        let raw = "\(system.sid)_\(client)"
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        let filtered = raw.unicodeScalars.map { allowed.contains($0) ? Character(String($0)) : "_" }
        let key = String(filtered).uppercased()
        return key.isEmpty ? "SAP_SYSTEM" : key
    }
}
