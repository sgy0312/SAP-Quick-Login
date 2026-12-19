import SwiftUI

private final class PreviewPresentation: ObservableObject {
    @Published var visible = false
}

struct ConnectionPreview: View {
    @EnvironmentObject private var store: SystemStore
    @StateObject private var presentation = PreviewPresentation()
    let draft: ConnectionDraft
    var original: SAPSystem? = nil

    var body: some View {
        Button("连接预览") { presentation.visible = true }
            .controlSize(.small)
            .popover(isPresented: $presentation.visible) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(original?.originLabel ?? "手动新增").foregroundStyle(.secondary)
                    switch Result(catching: { try resolveGUI() }) {
                    case .failure(let error): Text(error.localizedDescription).foregroundStyle(.red)
                    case .success(let gui):
                        Text("SAP GUI · 复制连接信息（不含账号和密码）").bold()
                        Text(ConnectionResolver.copyConnectionString(gui.copy))
                            .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Text("启动 · \(gui.launch.systemName) · \(gui.launch.server) · 客户端 \(gui.launch.clientLabel) · \(gui.launch.language)")
                        Text("\(gui.launch.routerServer ?? "直接连接") · \(gui.launch.user.isEmpty ? "登录前需填写 SAP 用户" : gui.launch.user)")
                        Divider()
                        let previous = original.flatMap { store.mcpConnections[MCPConnection.key(for: $0.id)] }
                        let form = MCPForm(system: gui.system, previous: previous)
                        Text("DSH · 同步时确认").bold()
                        DSHParameters(system: gui.system, client: form.client, url: form.url)
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .padding(16).frame(width: 400, alignment: .leading)
            }
    }

    private func resolveGUI() throws -> (copy: ResolvedConnection, launch: ResolvedConnection, system: SAPSystem) {
        let launch = try ConnectionResolver.resolve(draft, purpose: .launch, allowEmptyUser: true)
        if original == nil { try ConnectionResolver.validateNewSID(launch.sid) }
        let copy = try ConnectionResolver.resolve(draft, purpose: .copy)
        let system = SAPSystem(id: original?.id ?? "", name: launch.name, sid: launch.sid,
                               host: launch.host, port: launch.port, client: launch.client, user: launch.user,
                               lang: launch.language, systemName: launch.systemName, group: "", keychainKey: "",
                               routerHost: launch.routerHost, routerPort: launch.routerPort)
        return (copy, launch, system)
    }
}

struct DSHParameters: View {
    let system: SAPSystem
    let client: String
    let url: String

    private var address: String {
        guard let valid = MCPConnection.validatedURL(url),
              var parts = URLComponents(url: valid, resolvingAgainstBaseURL: false) else {
            return url.isEmpty ? "同步时填写 HTTPS 地址" : "地址无效"
        }
        let hidePath = !parts.path.isEmpty && parts.path != "/"
        parts.path = ""
        return (parts.string ?? "地址无效") + (hidePath ? "/…" : "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("ADT 地址（仅显示主机和端口）  \(address)")
            if let router = system.routerServer {
                Text("RFC 经 SAProuter \(router) → \(system.host)")
                Text(MCPLauncher.rfcLibrary == nil ? "未找到 RFC 运行库" : "RFC 运行库可用")
            } else {
                Text("HTTPS 直连")
            }
            switch Result(catching: { try ConnectionResolver.resolveMCP(system, client: client) }) {
            case .success(let target):
                Text("客户端 \(target.client) · \(target.user) · \(target.language)")
                if target.routerHost != nil, let port = Int(target.port) {
                    Text("RFC 实例号 \(String(format: "%02d", port - 3200))")
                }
            case .failure(let error):
                Text(error.localizedDescription).foregroundStyle(.secondary)
            }
            Text("只读 · 数据预览和自由 SQL 关闭").foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension SystemStore {
    func editDraft(for system: SAPSystem, menu: Bool) -> ConnectionDraft {
        var draft = ConnectionDraft(system: system)
        draft.name = menu ? menuEditName : manageName
        draft.client = menu ? menuEditClient : manageClient
        draft.user = menu ? menuEditUser : manageUser
        draft.language = menu ? menuEditLanguage : manageLanguage
        draft.routerHost = menu ? menuEditRouterHost : manageRouterHost
        draft.routerPort = menu ? menuEditRouterPort : manageRouterPort
        return draft
    }
}
