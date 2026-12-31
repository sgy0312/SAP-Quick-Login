import Foundation

@main struct Regression {
    @MainActor static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let files = MCPBridgeFiles(appDirectory: root)
        let url = root.appendingPathComponent("systems.json")
        let vault = PasswordVault.forMCP(at: root.appendingPathComponent("vault.json"))
        try vault.createMasterPassword("fixture-only", confirm: "fixture-only", saveMaster: false)
        try Data("[]".utf8).write(to: url)
        let store = SystemStore(bridge: files, vault: vault)
        let narrow = store.tableLayout(available: 400)
        precondition(narrow.tableWidth == 609)
        for width: CGFloat in [609, 610, 724, 900.5, 1400] {
            let layout = store.tableLayout(available: width)
            let columns = store.columnOrder.reduce(CGFloat.zero) { $0 + layout.columnWidth($1) }
            precondition(layout.tableWidth == width && columns + 206 == width)
            precondition(layout.columnWidth(.password) == 28 && layout.columnWidth(.sid) == 34)
        }
        let wide = store.tableLayout(available: 724)
        precondition(wide.columnWidth(.name) > 123 && wide.columnWidth(.server) > 100 && wide.columnWidth(.user) > 52)
        store.setColumnWidth(180, for: .name)
        let manual = store.tableLayout(available: 724)
        precondition(manual.columnWidth(.name) == 180 && manual.tableWidth == 724)
        precondition(store.tableLayout(available: 400).tableWidth == 666)
        precondition(store.systems.isEmpty)
        store.newSid = "dev"; store.newName = "A"; store.newUser = "EXAMPLE"
        store.newHost = "sap.invalid"; store.newClient = "001"; store.newPassword = "dummy"
        try store.addSystemFromForm()
        let a = store.systems[0]
        let copy = try ConnectionClipboard.connectionString(for: a)
        let launch = try Launcher.connectionString(for: a, password: "dummy")
        precondition(copy == "conn=/H/sap.invalid/S/3200&clnt=001&lang=EN&systemName=001")
        precondition(launch.contains("&systemName=DEV&expert=true"))
        for invalid in ["", "１２３", "002", "1"] {
            precondition((try? ConnectionResolver.resolveMCP(a, client: invalid)) == nil)
        }
        var routed = a; routed.routerHost = "router.invalid"
        let r = try ConnectionResolver.resolveMCP(routed, client: "001")
        precondition(r.routerPort == "3299")
        let address = "https://sap.invalid:44300"
        let rfc = MCPConnection(system: routed, url: URL(string: address)!, client: "001")
        let env = try rfc.environment(rfcLibrary: "/fixture")
        precondition(env["SAP_SYSTEMS"]!.contains("rfc") && !env["SAP_SYSTEMS"]!.contains("dummy"))
        try store.saveMCP(for: a, url: address, client: "001")
        let key = MCPConnection.key(for: a.id)
        let original = store.mcpConnections[key]!
        let pending = MCPStatusSnapshot(revision: original.revision, state: "connecting", toolCount: nil, lastError: nil)
        let start = original.requestedAt!
        precondition(original.syncState(online: true, snapshot: pending, now: start+44) == .syncing)
        precondition(original.syncState(online: true, snapshot: pending, now: start+45) == .unconfirmed)
        precondition(original.syncState(online: false, snapshot: pending, now: start+46) == .waitingForDSH)
        let heartbeat: [String: Any] = ["updatedAt": Date().timeIntervalSince1970, "entries": [key: ["revision": original.revision, "state": "connected"]]]
        try JSONSerialization.data(withJSONObject: heartbeat).write(to: root.appendingPathComponent("DSH-MCP/status.json"))
        store.refreshMCPStatus()
        precondition(store.mcpDisplayState(for: a) == .loaded && store.mcpTestResult(for: a) == nil)
        store.duplicateSystem(a)
        let b = store.systems[1]
        precondition(b.name == "A(1)" && b.origin == .duplicate && store.mcpConnections.count == 1)
        store.toggleSelection(a)
        precondition(store.selectionCount == 2)
        store.lastMainClickID = a.id
        store.lastMainClickTime = Date()
        store.menuBarSelectedID = b.id
        store.resetMainSelection()
        precondition(store.lastMainClickID == nil && store.lastMainClickTime == nil)
        for layout in [AppLayout.split, .compact] {
            store.layout = layout
            store.searchText = ""
            store.selectedGroup = a.group
            precondition(store.selectedSystem == nil && store.selectionCount == 0)
            store.selectSystem(a)
            precondition(store.selectedSystem?.id == a.id && store.selectionCount == 1)
            store.searchText = b.name
            precondition(store.selectedSystem == nil && store.selectionCount == 0)
            store.searchText = ""
            precondition(store.selectedSystem == nil && store.selectionCount == 0)
        }
        try store.savePassword("changed", for: a)
        let revision = store.mcpConnections[key]!.revision
        precondition(revision != original.revision && vault.password(for: b) == "dummy")
        precondition(store.mcpDisplayState(for: a) != .loaded)
        var incoming = a; incoming.host = "new.invalid"; incoming.lang = "ZH"; incoming.group = "new"
        let merged = SystemMerge.merge(existing: [a,b], imported: [incoming])
        precondition(merged.systems.map(\.id) == [a.id,b.id] && merged.systems[0].lang == a.lang && merged.systems[0].group == a.group)
        // A directory at the target forces the final atomic write to fail.
        let saved = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        store.deleteSystem(a)
        let rolledBack = try files.connections()
        precondition(store.errorMessage != nil && store.systems.count == 2 && rolledBack[key]?.revision == revision && vault.password(for: a) == "changed")
        try FileManager.default.removeItem(at: url); try saved.write(to: url)
        store.deletePassword(for: a)
        precondition(store.mcpConnections[key]?.revision != revision && vault.password(for: a) == nil)
        try store.savePassword("again", for: a)
        store.selectedSystemIDs = [a.id,b.id]; store.batchClient = "002"; store.applyBatchEdit()
        precondition(store.mcpDisplayState(for: store.systems[0]) == .needsReview)
        precondition(vault.password(for: store.systems[0]) == "again" && vault.password(for: store.systems[1]) == "dummy")
        store.deleteSelectedSystems()
        let final = try files.connections()
        precondition(final.isEmpty && vault.passwordCount == 0 && SystemStore(bridge: files, vault: vault).systems.isEmpty)

        // Keyboard navigation: arrows move through the visible order, skip
        // collapsed groups and stay inside bounds.
        func add(_ name: String, _ sid: String, _ group: String) throws {
            store.newName = name; store.newSid = sid; store.newHost = "sap.invalid"
            store.newPort = "3200"; store.newClient = "001"; store.newUser = "EXAMPLE"
            store.newLanguage = "EN"; store.newGroup = group; store.newPassword = ""
            try store.addSystemFromForm()
        }
        try add("Alpha", "AAA", "G1")
        try add("Beta", "BBB", "G2")
        try add("Gamma", "CCC", "G1")
        let ids = store.systems.map(\.id)
        precondition(ids.count == 3)

        store.layout = .split; store.searchText = ""; store.selectedGroup = nil
        store.resetMainSelection()
        precondition(store.selectedSystem == nil)
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[0])
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[1])
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[2])
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[2])
        precondition(store.moveMainSelection(by: -1) && store.selectedSystem?.id == ids[1])
        precondition(store.lastMainClickID == nil && store.selectionCount == 1)
        store.resetMainSelection()
        precondition(store.moveMainSelection(by: -1) && store.selectedSystem?.id == ids[2])

        store.selectedGroup = "G1"
        store.resetMainSelection()
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[0])
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[2])

        store.layout = .compact; store.selectedGroup = nil
        store.collapsedGroups = ["G1"]
        store.resetMainSelection()
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[1])
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[1])
        store.collapsedGroups = []

        store.searchText = "gamma"
        store.resetMainSelection()
        precondition(store.moveMainSelection(by: 1) && store.selectedSystem?.id == ids[2])
        store.searchText = "no-such-system"
        store.resetMainSelection()
        precondition(!store.moveMainSelection(by: 1) && store.selectedSystem == nil)
        store.searchText = ""

        store.collapsedGroups = ["G1"]
        store.menuBarSelectedID = nil
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[1])
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[1])
        store.collapsedGroups = []
        // Menu bar groups by workspace: G1 has Alpha and Gamma, then G2 has Beta.
        store.menuBarSelectedID = nil
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[0])
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[2])
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[1])
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[1])
        precondition(store.moveMenuBarSelection(by: -1) && store.menuBarSelectedID == ids[2])
        store.searchText = "alpha"
        store.menuBarSelectedID = nil
        precondition(store.moveMenuBarSelection(by: 1) && store.menuBarSelectedID == ids[0])
        store.searchText = "no-such-system"
        precondition(!store.moveMenuBarSelection(by: 1))
        store.searchText = ""

        print("PASS: resolver, RFC, sync, timeout, duplicate, merge, rollback, batch, delete, restart")
    }
}
