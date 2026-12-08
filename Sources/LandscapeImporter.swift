import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

enum LandscapeImportError: LocalizedError {
    case fileMissing
    case noSystems

    var errorDescription: String? {
        switch self {
        case .fileMissing:
            return "没有找到 SAP GUI 的 SAPGUILandscape.xml。请先启动一次 SAP GUI，或确认文件位于 ~/Library/Preferences/SAP/。"
        case .noSystems:
            return "SAP GUI 配置中没有找到可用的 SAPGUI 连接。"
        }
    }
}

enum LandscapeImporter {
    static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/SAP/SAPGUILandscape.xml")
    }

    static func load(from url: URL = defaultURL) throws -> [SAPSystem] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LandscapeImportError.fileMissing
        }

        let document = try XMLDocument(contentsOf: url, options: [])
        let serviceNodes = (try? document.nodes(forXPath: "//Services/Service")) ?? []

        var routerByID: [String: (host: String, port: String)] = [:]
        if let routers = try? document.nodes(forXPath: "//Routers/Router") {
            for router in routers {
                guard let element = router as? XMLElement,
                      let uuid = element.attribute(forName: "uuid")?.stringValue,
                      let value = element.attribute(forName: "router")?.stringValue,
                      let parsed = splitRouter(value) else { continue }
                routerByID[uuid] = parsed
            }
        }

        var groupByServiceID: [String: String] = [:]
        if let workspaces = try? document.nodes(forXPath: "//Workspaces/Workspace") {
            for workspace in workspaces {
                guard let workspaceElement = workspace as? XMLElement else { continue }
                if let items = try? workspaceElement.nodes(forXPath: "Item") {
                    for item in items {
                        guard let itemElement = item as? XMLElement,
                              let serviceID = itemElement.attribute(forName: "serviceid")?.stringValue,
                              groupByServiceID[serviceID] == nil else { continue }
                        groupByServiceID[serviceID] = "其他"
                    }
                }
                if let nodes = try? workspaceElement.nodes(forXPath: ".//Node") {
                    for node in nodes {
                        guard let nodeElement = node as? XMLElement,
                              let groupName = nodeElement.attribute(forName: "name")?.stringValue,
                              !groupName.isEmpty,
                              let items = try? nodeElement.nodes(forXPath: "Item") else { continue }
                        for item in items {
                            guard let itemElement = item as? XMLElement,
                                  let serviceID = itemElement.attribute(forName: "serviceid")?.stringValue else { continue }
                            groupByServiceID[serviceID] = groupName
                        }
                    }
                }
            }
        }

        var systems: [SAPSystem] = []
        for serviceNode in serviceNodes {
            guard let element = serviceNode as? XMLElement else { continue }
            guard element.attribute(forName: "type")?.stringValue == "SAPGUI" else { continue }

            let name = element.attribute(forName: "name")?.stringValue ?? ""
            let server = element.attribute(forName: "server")?.stringValue ?? ""
            guard !name.isEmpty, !server.isEmpty else { continue }

            let uuid = element.attribute(forName: "uuid")?.stringValue ?? name
            let systemID = element.attribute(forName: "systemid")?.stringValue ?? ""
            let user = element.attribute(forName: "user")?.stringValue ?? ""
            var client = element.attribute(forName: "client")?.stringValue ?? ""
            if client.hasPrefix("=") { client.removeFirst() }
            let sid = systemID.isEmpty
                ? (name.split(separator: " ").first.map(String.init) ?? name)
                : systemID
            let lang = element.attribute(forName: "language")?.stringValue ?? "EN"
            let group = groupByServiceID[uuid] ?? "其他"
            let (host, port) = splitServer(server)
            let routerID = element.attribute(forName: "routerid")?.stringValue ?? ""
            let router = routerByID[routerID]

            systems.append(
                SAPSystem(
                    id: uuid,
                    name: name,
                    sid: sid,
                    host: host,
                    port: port,
                    client: client,
                    user: user,
                    lang: lang,
                    systemName: sid,
                    group: group,
                    keychainKey: "com.jt.sapquicklogin.\(sid).\(client.isEmpty ? "default" : client).\(user.isEmpty ? "default" : user)",
                    routerHost: router?.host,
                    routerPort: router?.port
                )
            )
        }

        guard !systems.isEmpty else { throw LandscapeImportError.noSystems }
        return systems.sorted { lhs, rhs in
            if lhs.group != rhs.group { return groupRank(lhs.group) < groupRank(rhs.group) }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    private static func splitRouter(_ value: String) -> (host: String, port: String)? {
        let parts = value.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 4, parts[0] == "H", parts[2] == "S" else { return nil }
        return (String(parts[1]), String(parts[3]))
    }

    private static func splitServer(_ value: String) -> (String, String) {
        guard let colon = value.lastIndex(of: ":") else { return (value, "3200") }
        let host = String(value[..<colon])
        let port = String(value[value.index(after: colon)...])
        return (host, port.isEmpty ? "3200" : port)
    }

    private static func groupRank(_ group: String) -> Int {
        switch group {
        case "怡球": return 0
        case "七彩": return 1
        case "CFL": return 2
        case "其他": return 3
        default: return 4
        }
    }
}
