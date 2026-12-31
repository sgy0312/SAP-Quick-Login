import Foundation
import Combine
import AppKit

struct PendingLandscapeImport: Identifiable {
    let id = UUID()
    let imported: [SAPSystem]
    let addedCount: Int
    let updatedCount: Int
    let preservedCount: Int
    let missingCount: Int

    var summary: String {
        var value = "新增 \(addedCount) 个，更新 \(updatedCount) 个，保留 \(preservedCount) 个"
        if missingCount > 0 {
            value += "；SAP GUI 清单中已不存在 \(missingCount) 个，但不会被删除"
        }
        return value + "。"
    }
}

@MainActor
final class SystemStore: ObservableObject {
    @Published private(set) var systems: [SAPSystem] = []
    @Published var layout: AppLayout {
        didSet { UserDefaults.standard.set(layout.rawValue, forKey: "layout") }
    }
    @Published var searchText: String = "" {
        didSet { ensureSelectionVisible() }
    }
    @Published var sortColumn: SystemSortColumn?
    @Published var sortAscending = true
    @Published private(set) var customWidths: [SystemSortColumn: CGFloat] = [:]
    let colMCP: CGFloat = 72
    @Published var columnOrder: [SystemSortColumn] = [.name, .sid, .client, .server, .user, .language, .password] {
        didSet {
            UserDefaults.standard.set(columnOrder.map(\.rawValue), forKey: "columnOrder")
        }
    }
    @Published var selectedSystemIDs: Set<String> = []
    @Published var selectedID: String? {
        didSet {
            if let id = selectedID {
                if !selectedSystemIDs.contains(id) {
                    selectedSystemIDs = [id]
                }
            } else {
                selectedSystemIDs = []
            }
        }
    }
    @Published var selectedGroup: String? {
        didSet { ensureSelectionVisible() }
    }
    @Published var menuBarSelectedID: String?
    @Published var passwordPrompt: SAPSystem?
    @Published var toast: String?
    @Published var errorMessage: String?
    @Published var pendingLandscapeImport: PendingLandscapeImport?
    @Published var collapsedGroups: Set<String> = []
    @Published var showManagePasswords = false
    @Published var passwordDraft = ""
    @Published var passwordError: String?
    @Published var manageSelectionID: String?
    @Published var manageName = ""
    @Published var manageClient = ""
    @Published var manageRouterHost = ""
    @Published var manageRouterPort = ""
    @Published var manageUser = ""
    @Published var manageLanguage = "EN"
    @Published var managePassword = ""
    @Published var manageError: String?
    @Published var showDeleteSystemConfirm = false
    @Published var showMenuDeleteSystemConfirm = false
    @Published var showNewSystem = false
    @Published var showBatchEdit = false
    @Published var showBatchDeleteConfirm = false
    @Published var batchGroup = ""
    @Published var batchClient = ""
    @Published var batchLanguage = ""
    @Published var batchRouterHost = ""
    @Published var batchRouterPort = ""
    @Published var batchError: String?

    @Published var newName = ""
    @Published var newSid = ""
    @Published var newHost = ""
    @Published var newPort = "3200"
    @Published var newClient = ""
    @Published var newUser = ""
    @Published var newLanguage = "EN"
    @Published var newGroup = "其他"
    @Published var newRouterHost = ""
    @Published var newRouterPort = "3299"
    @Published var newPassword = ""
    @Published var newError: String?

    @Published var menuEditingSystem: SAPSystem?
    @Published var menuEditName = ""
    @Published var menuEditClient = ""
    @Published var menuEditRouterHost = ""
    @Published var menuEditRouterPort = ""
    @Published var menuEditUser = ""
    @Published var menuEditLanguage = ""
    @Published var menuEditPassword = ""
    @Published var menuEditError: String?
    @Published var draggingSystemID: String?
    @Published var dropTargetSystemID: String?
    @Published var lastMenuClickID: String?
    @Published var lastMenuClickTime: Date?
    @Published var lastMainClickID: String?
    @Published var lastMainClickTime: Date?
    @Published var hoveredRowID: String?
    @Published var mcpForm: MCPForm?
    @Published private(set) var mcpConnections: [String: MCPConnection] = [:]
    @Published private(set) var mcpStatus: [String: MCPStatusSnapshot] = [:]
    @Published private(set) var mcpTestResults: [String: MCPTestResult] = [:]
    @Published private(set) var mcpTestingKeys: Set<String> = []
    @Published private(set) var mcpBridgeOnline = false

    @Published private var expiredRequests = Set<String>()
    static let shared = SystemStore()

    private let storeURL: URL
    private var toastTask: Task<Void, Never>?

    private let vault: PasswordVault
    private let bridge: MCPBridgeFiles

    init(bridge: MCPBridgeFiles = .local, vault: PasswordVault? = nil) {
        self.bridge = bridge
        self.vault = vault ?? PasswordVault.shared
        let savedLayout = UserDefaults.standard.string(forKey: "layout")
        let chosenLayout = AppLayout(rawValue: savedLayout ?? "") ?? .split
        layout = chosenLayout
        UserDefaults.standard.set(chosenLayout.rawValue, forKey: "layout")

        let directory = bridge.appDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        storeURL = directory.appendingPathComponent("systems.json")

        if let saved = UserDefaults.standard.stringArray(forKey: "columnOrder") {
            let parsed = saved.compactMap(SystemSortColumn.init(rawValue:))
            if parsed.count == SystemSortColumn.allCases.count,
               Set(parsed).count == parsed.count {
                columnOrder = parsed
            }
        }

        load()
        loadMCPTestResults()
        refreshMCPStatus()
    }

    var orderedGroupNames: [String] {
        var names: [String] = []
        for preferred in ["怡球", "七彩", "CFL", "其他"] where systems.contains(where: { $0.group == preferred }) {
            names.append(preferred)
        }
        for system in systems where !names.contains(system.group) {
            names.append(system.group)
        }
        return names
    }

    var visibleSystems: [SAPSystem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let groupFilter = layout == .split ? selectedGroup : nil
        var result = systems.filter { system in
            if let groupFilter, system.group != groupFilter { return false }
            if query.isEmpty { return true }
            return system.searchBlob.contains(query)
        }
        if let sortColumn {
            result.sort { lhs, rhs in
                let ordered: ComparisonResult
                switch sortColumn {
                case .name:
                    ordered = lhs.name.localizedStandardCompare(rhs.name)
                case .sid:
                    ordered = lhs.sid.localizedStandardCompare(rhs.sid)
                case .client:
                    ordered = lhs.clientLabel.localizedStandardCompare(rhs.clientLabel)
                case .server:
                    ordered = lhs.server.localizedStandardCompare(rhs.server)
                case .user:
                    ordered = lhs.displayUser.localizedStandardCompare(rhs.displayUser)
                case .language:
                    ordered = lhs.lang.localizedStandardCompare(rhs.lang)
                case .password:
                    ordered = lhs.isPasswordSaved == rhs.isPasswordSaved ? .orderedSame : (lhs.isPasswordSaved ? .orderedDescending : .orderedAscending)
                }
                if ordered == .orderedSame {
                    return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                }
                return sortAscending ? ordered == .orderedAscending : ordered == .orderedDescending
            }
        }
        return result
    }

    func toggleSort(_ column: SystemSortColumn) {
        if sortColumn == column {
            sortAscending.toggle()
        } else {
            sortColumn = column
            sortAscending = true
        }
    }

    var filteredGroups: [SystemGroup] {
        orderedGroupNames.compactMap { name in
            let matches = visibleSystems.filter { $0.group == name }
            guard !matches.isEmpty else { return nil }
            return SystemGroup(name: name, systems: matches)
        }
    }

    var menuBarGroups: [SystemGroup] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return orderedGroupNames.compactMap { name in
            let matches = systems.filter { system in
                system.group == name && (query.isEmpty || system.searchBlob.contains(query))
            }
            guard !matches.isEmpty else { return nil }
            return SystemGroup(name: name, systems: matches)
        }
    }

    var groupCounts: [String: Int] {
        Dictionary(grouping: systems, by: \.group).mapValues(\.count)
    }

    var savedCount: Int {
        systems.filter(\.isPasswordSaved).count
    }

    func setColumnWidth(_ width: CGFloat, for column: SystemSortColumn) {
        customWidths[column] = width
    }

    func tableLayout(available: CGFloat) -> SystemTableLayout {
        SystemTableLayout(available: available, custom: customWidths, mcpWidth: colMCP)
    }

    func moveColumn(_ source: SystemSortColumn, after target: SystemSortColumn) {
        guard source != target,
              let sourceIndex = columnOrder.firstIndex(of: source) else { return }
        let column = columnOrder.remove(at: sourceIndex)
        let targetIndex = columnOrder.firstIndex(of: target) ?? columnOrder.count - 1
        columnOrder.insert(column, at: min(targetIndex + 1, columnOrder.count))
    }

    var selectedSystem: SAPSystem? {
        systems.first { $0.id == selectedID }
    }

    var selectedSystems: [SAPSystem] {
        systems.filter { selectedSystemIDs.contains($0.id) }
    }

    var selectionCount: Int { selectedSystemIDs.count }

    func resetMainSelection() {
        selectedID = nil // Also clears the batch selection through didSet.
        lastMainClickID = nil
        lastMainClickTime = nil
    }

    /// Order of rows as shown in the main window, skipping collapsed groups.
    var mainKeyboardSystems: [SAPSystem] {
        switch layout {
        case .split:
            return visibleSystems
        case .compact:
            return filteredGroups.flatMap { group in
                collapsedGroups.contains(group.name) ? [] : group.systems
            }
        }
    }

    /// Order of rows as shown in the menu bar popover, skipping collapsed groups.
    var menuBarVisibleSystems: [SAPSystem] {
        menuBarGroups.flatMap { group in
            collapsedGroups.contains(group.name) ? [] : group.systems
        }
    }

    @discardableResult
    func moveMainSelection(by offset: Int) -> Bool {
        let list = mainKeyboardSystems
        guard !list.isEmpty, offset != 0 else { return false }
        let current = selectedID.flatMap { id in list.firstIndex { $0.id == id } }
        let index: Int
        if let current {
            index = min(max(current + offset, 0), list.count - 1)
        } else {
            index = offset > 0 ? 0 : list.count - 1
        }
        let target = list[index]
        selectedSystemIDs = [target.id]
        selectedID = target.id
        lastMainClickID = nil
        lastMainClickTime = nil
        return true
    }

    @discardableResult
    func moveMenuBarSelection(by offset: Int) -> Bool {
        let list = menuBarVisibleSystems
        guard !list.isEmpty, offset != 0 else { return false }
        let current = menuBarSelectedID.flatMap { id in list.firstIndex { $0.id == id } }
        let index = current.map { min(max($0 + offset, 0), list.count - 1) }
            ?? (offset > 0 ? 0 : list.count - 1)
        menuBarSelectedID = list[index].id
        lastMenuClickID = nil
        lastMenuClickTime = nil
        return true
    }

    func selectSystem(_ system: SAPSystem, modifiers: NSEvent.ModifierFlags = []) {
        if modifiers.contains(.shift),
           let anchorID = selectedID,
           let anchor = visibleSystems.firstIndex(where: { $0.id == anchorID }),
           let target = visibleSystems.firstIndex(where: { $0.id == system.id }) {
            let range = anchor <= target ? anchor...target : target...anchor
            selectedSystemIDs.formUnion(visibleSystems[range].map(\.id))
            selectedID = system.id
        } else if modifiers.contains(.command) {
            if selectedSystemIDs.contains(system.id) {
                selectedSystemIDs.remove(system.id)
                if selectedID == system.id {
                    selectedID = selectedSystemIDs.first
                }
            } else {
                selectedSystemIDs.insert(system.id)
                selectedID = system.id
            }
        } else {
            selectedSystemIDs = [system.id]
            selectedID = system.id
        }
    }

    func toggleSelection(_ system: SAPSystem) {
        if selectedSystemIDs.contains(system.id) {
            selectedSystemIDs.remove(system.id)
            if selectedID == system.id {
                selectedID = selectedSystemIDs.first
            }
        } else {
            selectedSystemIDs.insert(system.id)
            selectedID = system.id
        }
    }

    func handleMainRowClick(_ system: SAPSystem) {
        let flags = NSEvent.modifierFlags
        let now = Date()
        if flags.intersection([.command, .shift]).isEmpty,
           lastMainClickID == system.id,
           let last = lastMainClickTime,
           now.timeIntervalSince(last) < NSEvent.doubleClickInterval {
            lastMainClickID = nil
            lastMainClickTime = nil
            selectedSystemIDs = [system.id]
            selectedID = system.id
            requestLaunch(system)
        } else {
            lastMainClickID = system.id
            lastMainClickTime = now
            selectSystem(system, modifiers: flags)
        }
    }

    func refreshMCPStatus() {
        let files = bridge
        if let connections = try? files.connections(), connections != mcpConnections {
            mcpConnections = connections
        }
        let status = files.status()
        if mcpBridgeOnline != (status != nil) { mcpBridgeOnline = status != nil }
        let snapshots = mcpConnections.reduce(into: [String: MCPStatusSnapshot]()) { result, pair in
            guard let entry = status?.entries[pair.key], entry.revision == pair.value.revision else { return }
            result[pair.key] = MCPStatusSnapshot(
                revision: entry.revision,
                state: entry.state,
                toolCount: entry.toolCount,
                lastError: entry.state == "failed" ? "DSH 未能加载 MCP 服务，请检查连接设置并重新同步。" : nil
            )
        }
        if snapshots != mcpStatus { mcpStatus = snapshots }
        // Publish only deadline transitions, even if the plugin keeps returning connecting.
        let now = Date().timeIntervalSince1970
        let expired = Set(mcpConnections.compactMap { key, value in
            value.syncState(online: mcpBridgeOnline, snapshot: snapshots[key], now: now) == .unconfirmed ? key : nil
        })
        if expired != expiredRequests { expiredRequests = expired }
    }

    private func dshState(for system: SAPSystem) -> MCPDisplayState {
        let key = MCPConnection.key(for: system.id)
        guard let connection = mcpConnections[key] else { return .notSynced }
        guard connection.matches(system) else { return .needsReview }
        guard system.isPasswordSaved else { return .needsCredential }
        return connection.syncState(online: mcpBridgeOnline, snapshot: mcpStatus[key], now: Date().timeIntervalSince1970)
    }

    func mcpDisplayState(for system: SAPSystem) -> MCPDisplayState {
        let state = dshState(for: system)
        guard state == .loaded else { return state }
        if mcpTestingKeys.contains(MCPConnection.key(for: system.id)) { return .testing }
        guard let result = mcpTestResult(for: system) else { return .loaded }
        return result.success ? .verified : .testFailed
    }

    func mcpDSHStatusText(for system: SAPSystem) -> String {
        let key = MCPConnection.key(for: system.id)
        switch dshState(for: system) {
        case .notSynced: return "尚未同步"
        case .needsReview: return "连接参数已变化，请重新确认"
        case .needsCredential: return system.isPasswordSaved ? "DSH 等待密码库授权" : "尚未保存密码"
        case .waitingForDSH: return "等待 DSH 插件上线"
        case .loaded:
            if let count = mcpStatus[key]?.toolCount { return "DSH 已加载 · \(count) 个工具" }
            return "DSH 已加载"
        case .failed: return mcpStatus[key]?.lastError ?? "同步失败"
        case .unconfirmed: return mcpConnections[key]?.requestedAt == nil ? "旧配置未收到加载确认" : "45 秒内未收到 DSH 加载确认"
        default: return "已保存，等待 DSH 确认"
        }
    }

    func mcpTestResult(for system: SAPSystem) -> MCPTestResult? {
        let key = MCPConnection.key(for: system.id)
        guard let connection = mcpConnections[key], connection.matches(system), system.isPasswordSaved,
              let result = mcpTestResults[key],
              result.revision == connection.revision else { return nil }
        return result
    }

    func testSAPConnection(for system: SAPSystem) {
        refreshMCPStatus()
        let key = MCPConnection.key(for: system.id)
        guard !mcpTestingKeys.contains(key) else { return }
        guard let system = systems.first(where: { $0.id == system.id }),
              let connection = mcpConnections[key], connection.matches(system),
              (try? ConnectionResolver.resolveMCP(system, client: connection.client)) != nil else {
            errorMessage = "请先把此系统同步到 DSH，再测试 SAP 连接。"
            return
        }
        guard let password = vault.password(for: system), !password.isEmpty else {
            errorMessage = "请先为 \(system.name) 保存密码，再测试 SAP 连接。"
            return
        }
        guard let node = MCPLauncher.nodeExecutable,
              let server = MCPLauncher.mcpServerPath,
              let modules = MCPLauncher.nodeModulePath,
              let script = Bundle.main.url(forResource: "connection-test", withExtension: "cjs")?.path else {
            recordMCPTestFailure(
                key: key,
                revision: connection.revision,
                stage: "配置检查",
                message: "找不到 Node、MCP 服务或测试脚本。"
            )
            return
        }
        let rfcLibrary = system.routerHost?.isEmpty == false ? MCPLauncher.rfcLibrary : nil
        if system.routerHost?.isEmpty == false, rfcLibrary == nil {
            recordMCPTestFailure(
                key: key,
                revision: connection.revision,
                stage: "配置检查",
                message: "找不到 SAP NetWeaver RFC 库。"
            )
            return
        }

        mcpTestingKeys.insert(key)
        let testerConnection = connection
        let testerSystem = system
        Task.detached(priority: .userInitiated) {
            let outcome = MCPConnectionTester.run(
                connection: testerConnection,
                system: testerSystem,
                password: password,
                rfcLibrary: rfcLibrary,
                nodeExecutable: node,
                serverPath: server,
                nodeModulePath: modules,
                scriptPath: script
            )
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.mcpTestingKeys.remove(key)
                self.refreshMCPStatus()
                guard self.mcpConnections[key]?.revision == connection.revision,
                      self.systems.contains(where: { connection.matches($0) && $0.isPasswordSaved }) else { return }
                self.mcpTestResults[key] = MCPTestResult(
                    revision: connection.revision,
                    success: outcome.success,
                    stage: outcome.stage,
                    message: outcome.message,
                    testedAt: Date()
                )
                self.persistMCPTestResults()
                self.showToast(outcome.success ? "SAP 连接验证通过" : "SAP 连接测试失败：\(outcome.stage)")
            }
        }
    }

    private func recordMCPTestFailure(key: String, revision: String, stage: String, message: String) {
        mcpTestResults[key] = MCPTestResult(
            revision: revision,
            success: false,
            stage: stage,
            message: message,
            testedAt: Date()
        )
        persistMCPTestResults()
        showToast("SAP 连接测试失败：\(stage)")
    }

    func syncMCP(for system: SAPSystem, review: Bool = false) {
        refreshMCPStatus()
        let previous = mcpConnections[MCPConnection.key(for: system.id)]
        guard !review, let previous, previous.matches(system) else {
            mcpForm = MCPForm(system: system, previous: previous)
            return
        }
        do {
            try saveMCP(for: system, url: previous.url, client: previous.client)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resyncMCP(for system: SAPSystem) {
        refreshMCPStatus()
        guard let previous = mcpConnections[MCPConnection.key(for: system.id)], previous.matches(system) else {
            syncMCP(for: system, review: true)
            return
        }
        do {
            try saveMCP(for: system, url: previous.url, client: previous.client, forceNewRevision: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveMCP(for system: SAPSystem, url: String, client: String, forceNewRevision: Bool = false) throws {
        guard let current = systems.first(where: { $0.id == system.id }), MCPSource(current) == MCPSource(system), current.lang == system.lang, current.sid == system.sid else {
            throw MCPSyncError.needsReview
        }
        let client = try ConnectionResolver.resolveMCP(current, client: client).client
        guard let url = MCPConnection.validatedURL(url) else { throw MCPSyncError.invalidConnection }
        let files = bridge
        var connections = try files.connections()
        let key = MCPConnection.key(for: current.id)
        if !forceNewRevision,
           var existing = connections[key],
           existing.matches(current),
           existing.url == url.absoluteString,
           existing.client == client {
            existing.requestedAt = Date().timeIntervalSince1970
            connections[key] = existing
            try files.save(connections)
            refreshMCPStatus()
            showToast("配置未变化，正在确认 DSH 状态")
            return
        }
        let connection = MCPConnection(system: current, url: url, client: client, existingName: connections[key]?.name)
        _ = try connection.environment(rfcLibrary: current.routerHost?.isEmpty == false ? MCPLauncher.rfcLibrary : nil)
        connections[key] = connection
        try files.save(connections)
        mcpTestResults.removeValue(forKey: key)
        persistMCPTestResults()
        refreshMCPStatus()
        if !current.isPasswordSaved {
            showToast("已保存同步设置，补充密码后将自动刷新 DSH")
        } else {
            showToast(mcpBridgeOnline ? "正在同步到 DSH" : "已保存同步设置，等待 DSH 插件")
        }
    }

    func disconnectMCP(for system: SAPSystem) {
        do {
            let files = bridge
            var connections = try files.connections()
            guard connections.removeValue(forKey: MCPConnection.key(for: system.id)) != nil else { return }
            try files.save(connections)
            mcpTestResults.removeValue(forKey: MCPConnection.key(for: system.id))
            persistMCPTestResults()
            refreshMCPStatus()
            showToast("已取消 MCP 同步")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // Remove registrations before deleting credentials. Publish new revisions only after the vault write.
    private func commit(_ next: [SAPSystem], passwords: [String: String] = [:],
                        deletingPasswords: Set<String> = []) throws {
        let before = try bridge.connections()
        var after = before
        var invalidated = Set<String>()
        let byID = Dictionary(next.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for old in systems {
            let key = MCPConnection.key(for: old.id)
            guard let new = byID[old.id] else {
                after[key] = nil
                invalidated.insert(key)
                continue
            }
            if MCPSource(old) != MCPSource(new) || old.lang != new.lang || old.sid != new.sid
                || passwords[new.id] != nil || deletingPasswords.contains(old.id) {
                after[key]?.revision = UUID().uuidString
                after[key]?.requestedAt = Date().timeIntervalSince1970
                invalidated.insert(key)
            }
        }
        let knownIDs = Set(systems.map(\.id))
        for added in next where !knownIDs.contains(added.id) {
            let key = MCPConnection.key(for: added.id)
            after[key] = nil // A previously deleted UUID must not revive a stale registration.
            invalidated.insert(key)
        }
        var published = false
        func publish() throws {
            if !published && before != after {
                try bridge.save(after)
                published = true
            }
        }
        do {
            if after.count < before.count { try publish() }
            try vault.changePasswords({ values in
                for old in systems {
                    guard let new = byID[old.id], !deletingPasswords.contains(old.id) else {
                        values[old.credentialKey] = nil
                        continue
                    }
                    if old.credentialKey != new.credentialKey, let value = values.removeValue(forKey: old.credentialKey) {
                        values[new.credentialKey] = value
                    }
                }
                for (id, password) in passwords {
                    if let system = byID[id] { values[system.credentialKey] = password }
                }
            }) {
                try publish()
                try persistSystems(next)
            }
        } catch {
            if published {
                do { try bridge.save(before) } catch {
                    throw NSError(domain: "SAPQuickLogin", code: 32, userInfo: [NSLocalizedDescriptionKey: "清单保存失败，DSH 配置回滚失败，请核对同步状态。"])
                }
            }
            throw error
        }
        systems = next
        refreshPasswordFlags()
        for key in invalidated { mcpTestResults[key] = nil }
        persistMCPTestResults()
        refreshMCPStatus()
    }

    private func loadMCPTestResults() {
        guard let data = UserDefaults.standard.data(forKey: "mcpTestResults"),
              let decoded = try? JSONDecoder().decode([String: MCPTestResult].self, from: data) else { return }
        mcpTestResults = decoded
    }

    private func persistMCPTestResults() {
        guard let data = try? JSONEncoder().encode(mcpTestResults) else { return }
        UserDefaults.standard.set(data, forKey: "mcpTestResults")
    }

    func beginBatchEdit() {
        guard !selectedSystemIDs.isEmpty else { return }
        batchGroup = ""
        batchClient = ""
        batchLanguage = ""
        batchRouterHost = ""
        batchRouterPort = ""
        batchError = nil
        showBatchEdit = true
    }

    func applyBatchEdit() {
        guard !selectedSystemIDs.isEmpty else { return }
        let group = batchGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        let client = batchClient.trimmingCharacters(in: .whitespacesAndNewlines)
        let language = batchLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        let routerHost = batchRouterHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let routerPort = batchRouterPort.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            if !client.isEmpty {
                _ = try ConnectionResolver.normalizedClient(client, allowEmpty: false)
            }
            if !language.isEmpty {
                _ = try ConnectionResolver.normalizedLanguage(language)
            }
            if !routerHost.isEmpty {
                _ = try ConnectionResolver.normalizedRouter(host: routerHost, port: routerPort)
            }
        } catch {
            batchError = error.localizedDescription
            return
        }

        var replacements: [(index: Int, system: SAPSystem)] = []
        for index in systems.indices where selectedSystemIDs.contains(systems[index].id) {
            let old = systems[index]
            var draft = ConnectionDraft(system: old)
            if !client.isEmpty { draft.client = client }
            if !language.isEmpty { draft.language = language }
            if !routerHost.isEmpty {
                draft.routerHost = routerHost
                draft.routerPort = routerPort
            }
            guard let resolved = try? ConnectionResolver.resolve(draft, purpose: .launch, allowEmptyUser: true) else {
                batchError = "系统 \(old.name) 的连接参数无效，请检查后再试。"
                return
            }
            var updated = old
            if !group.isEmpty { updated.group = group }
            updated.client = resolved.client
            updated.lang = resolved.language
            updated.routerHost = resolved.routerHost
            updated.routerPort = resolved.routerPort
            replacements.append((index, updated))
        }

        var next = systems
        for replacement in replacements {
            next[replacement.index] = replacement.system
            next[replacement.index].keychainKey = replacement.system.credentialKey
        }
        do {
            try commit(next)
        } catch {
            batchError = "批量修改未能保存：\(error.localizedDescription)"
            return
        }
        refreshPasswordFlags()
        showBatchEdit = false
        batchError = nil
        showToast("已批量修改 \(selectedSystemIDs.count) 个系统")
    }

    func duplicateSelectedSystems() {
        guard !selectedSystemIDs.isEmpty else { return }
        let (updated, copies) = Self.duplicates(of: systems, selectedIDs: selectedSystemIDs)
        guard let first = copies.first else { return }
        do {
            try vault.copyPasswords(for: copies) {
                try persistSystems(updated)
            }
            systems = updated
            selectedSystemIDs = Set(copies.map { $0.copy.id })
            selectedID = first.copy.id
            refreshPasswordFlags()
            let passwordCount = copies.filter { vault.hasPassword(for: $0.copy) }.count
            if copies.count == 1 {
                showToast(passwordCount > 0
                    ? "已复制 \(first.copy.name)，密码已独立保存"
                    : "已复制 \(first.copy.name)，未设置密码")
            } else {
                showToast("已复制 \(copies.count) 个系统，独立保存了 \(passwordCount) 个密码")
            }
        } catch {
            errorMessage = "复制失败。\(error.localizedDescription)"
        }
    }

    func duplicateSystem(_ system: SAPSystem) {
        selectedSystemIDs = [system.id]
        selectedID = system.id
        duplicateSelectedSystems()
    }

    static func duplicates(of systems: [SAPSystem], selectedIDs: Set<String>) -> (result: [SAPSystem], copies: [(source: SAPSystem, copy: SAPSystem)]) {
        var names = Set(systems.map(\.name))
        var result: [SAPSystem] = []
        var copies: [(source: SAPSystem, copy: SAPSystem)] = []

        for system in systems {
            result.append(system)
            guard selectedIDs.contains(system.id) else { continue }
            let baseName = duplicateBaseName(system.name)
            var number = 1
            while names.contains("\(baseName)(\(number))") { number += 1 }

            var copy = system
            copy.id = UUID().uuidString
            copy.name = "\(baseName)(\(number))"
            copy.isLocalCopy = true
            copy.origin = .duplicate
            copy.missingFromLandscape = nil
            copy.keychainKey = copy.credentialKey
            copy.lastUsed = nil
            names.insert(copy.name)
            copies.append((source: system, copy: copy))
            result.append(copy)
        }
        return (result, copies)
    }

    private static func duplicateBaseName(_ name: String) -> String {
        guard let suffix = name.range(of: #"\(\d+\)$"#, options: .regularExpression) else { return name }
        return String(name[..<suffix.lowerBound])
    }

    func deleteSelectedSystems() {
        let ids = selectedSystemIDs
        guard !ids.isEmpty else { return }
        do {
            try deleteSystems(ids: ids)
            showBatchDeleteConfirm = false
            showToast("已删除 \(ids.count) 个系统")
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    func deletionMessage(for ids: Set<String>) -> String {
        let selected = systems.filter { ids.contains($0.id) }
        let passwordCount = selected.filter(\.isPasswordSaved).count
        let mcpCount = selected.filter { mcpConnections[MCPConnection.key(for: $0.id)] != nil }.count
        var parts: [String] = []
        if !selected.isEmpty { parts.append("\(selected.count) 个系统") }
        if passwordCount > 0 { parts.append("\(passwordCount) 个已保存密码") }
        if mcpCount > 0 { parts.append("\(mcpCount) 个 DSH 同步配置") }
        let target = parts.isEmpty ? "所选条目" : parts.joined(separator: "、")
        let local = selected.filter { $0.displayOrigin != .sapGUI }.count
        let warning = local > 0 ? "其中 \(local) 个本地条目无法通过 SAP GUI 导入恢复。" : ""
        return "将删除 \(target)。\(warning)不会修改 SAP GUI 原始配置。"
    }

    private func deleteSystems(ids: Set<String>) throws {
        let removed = systems.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return }

        try commit(systems.filter { !ids.contains($0.id) })
        selectedSystemIDs.subtract(ids)
        if let selectedID, ids.contains(selectedID) {
            self.selectedID = selectedSystemIDs.first
        }
        if let manageSelectionID, ids.contains(manageSelectionID) {
            self.manageSelectionID = systems.first?.id
        }
        if let selectedGroup, !systems.contains(where: { $0.group == selectedGroup }) {
            self.selectedGroup = nil
        }
    }

    func ensureSelectionVisible() {
        guard let selectedID else { return }
        let visible = Set(visibleSystems.map(\.id))
        selectedSystemIDs.formIntersection(visible)
        if !visible.contains(selectedID) {
            self.selectedID = selectedSystemIDs.first
            lastMainClickID = nil
            lastMainClickTime = nil
        }
    }

    func hasPassword(for system: SAPSystem) -> Bool {
        vault.hasPassword(for: system)
    }

    func load() {
        guard FileManager.default.fileExists(atPath: storeURL.path) else {
            importFromLandscape(silent: true)
            return
        }
        let decoded: [SAPSystem]
        do {
            let data = try Data(contentsOf: storeURL)
            decoded = try JSONDecoder().decode([SAPSystem].self, from: data)
        } catch {
            backupStoreFile(reason: "unreadable")
            systems = []
            errorMessage = "系统清单无法读取，原文件已保留备份。你可以从 SAP GUI 重新导入。"
            return
        }
        var values = decoded
        let migrated = migrateOrigins(in: &values)
        systems = values
        if migrated {
            backupStoreFile(reason: "origin-migration")
            do {
                try persistSystems(systems)
            } catch {
                errorMessage = "系统清单来源标记未能保存：\(error.localizedDescription)"
            }
        }
        refreshPasswordFlags()
    }

    func importFromLandscape(silent: Bool = false) {
        do {
            let imported = try LandscapeImporter.load()
            try applyLandscapeImport(imported, silent: silent)
        } catch {
            if !silent {
                errorMessage = error.localizedDescription
            }
        }
    }

    func requestImportFromLandscape() {
        do {
            let imported = try LandscapeImporter.load()
            let preview = SystemMerge.merge(existing: systems, imported: imported)
            pendingLandscapeImport = PendingLandscapeImport(
                imported: imported,
                addedCount: preview.addedCount,
                updatedCount: preview.updatedCount,
                preservedCount: preview.preservedCount,
                missingCount: preview.missingCount
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmLandscapeImport() {
        guard let pending = pendingLandscapeImport else { return }
        pendingLandscapeImport = nil
        do {
            try applyLandscapeImport(pending.imported, silent: false)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func applyLandscapeImport(_ imported: [SAPSystem], silent: Bool) throws {
        let merge = SystemMerge.merge(existing: systems, imported: imported)
        if silent {
            try persistSystems(merge.systems)
            systems = merge.systems
            refreshPasswordFlags()
        } else {
            try commit(merge.systems)
        }
        if !silent {
            var message = "已从 SAP GUI 导入：新增 \(merge.addedCount)，更新 \(merge.updatedCount)，保留 \(merge.preservedCount)"
            if merge.missingCount > 0 {
                message += "，清单中已不存在 \(merge.missingCount)"
            }
            showToast(message)
        }
    }

    @discardableResult
    private func migrateOrigins(in values: inout [SAPSystem]) -> Bool {
        guard values.contains(where: { $0.origin == nil || $0.origin == .unknown }) else { return false }
        let landscapeIDs: Set<String>? = {
            guard let imported = try? LandscapeImporter.load() else { return nil }
            return Set(imported.map(\.id))
        }()
        var changed = false
        for index in values.indices where values[index].origin == nil {
            if values[index].isLocalCopy == true {
                values[index].origin = .duplicate
            } else if let landscapeIDs, landscapeIDs.contains(values[index].id) {
                values[index].origin = .sapGUI
            } else if landscapeIDs != nil {
                values[index].origin = .manual
            } else {
                values[index].origin = .unknown
            }
            changed = true
        }
        if let landscapeIDs {
            for index in values.indices
                where values[index].origin == .unknown
                && values[index].isLocalCopy != true
                && !landscapeIDs.contains(values[index].id) {
                values[index].origin = .manual
                changed = true
            }
        }
        return changed
    }

    private func backupStoreFile(reason: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let folder = storeURL.deletingLastPathComponent()
            .appendingPathComponent("Backups/\(reason)-\(formatter.string(from: Date()))", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let destination = folder.appendingPathComponent("systems.json")
        try? FileManager.default.copyItem(at: storeURL, to: destination)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    func save() {
        do { try persistSystems(systems) } catch { errorMessage = error.localizedDescription }
    }

    private func persistSystems(_ values: [SAPSystem]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(values).write(to: storeURL, options: .atomic)
    }

    func refreshPasswordFlags() {
        for index in systems.indices {
            systems[index].isPasswordSaved = vault.hasPassword(for: systems[index])
        }
    }

    func migrateKeychainIfNeeded() {
        guard vault.isUnlocked else { return }
        for system in systems {
            guard vault.password(for: system) == nil,
                  KeychainStore.hasPassword(for: system),
                  let legacyPassword = KeychainStore.password(for: system) else { continue }
            do {
                try commit(systems, passwords: [system.id: legacyPassword])
                KeychainStore.deletePassword(for: system)
            } catch { errorMessage = error.localizedDescription; return }
        }
        refreshPasswordFlags()
    }

    func savePassword(_ password: String, for system: SAPSystem) throws {
        guard systems.contains(where: { $0.credentialKey == system.credentialKey }) else { throw MCPSyncError.needsReview }
        try commit(systems, passwords: [system.id: password])
        showToast("密码已保存到加密密码库")
    }

    func updateSystemSettings(for system: SAPSystem, name: String, client: String, routerHost: String, routerPort: String, user: String, language: String, password: String?) throws {
        guard let index = systems.firstIndex(where: { $0.id == system.id }) else { return }
        let previous = systems[index]
        var draft = ConnectionDraft(system: previous)
        draft.name = name
        draft.client = client
        draft.routerHost = routerHost
        draft.routerPort = routerPort
        draft.user = user
        draft.language = language
        let resolved = try ConnectionResolver.resolve(draft, purpose: .launch, allowEmptyUser: false)
        var updated = previous
        updated.name = resolved.name
        updated.client = resolved.client
        updated.routerHost = resolved.routerHost
        updated.routerPort = resolved.routerPort
        updated.user = resolved.user
        updated.lang = resolved.language
        updated.keychainKey = updated.credentialKey

        var next = systems
        next[index] = updated
        var changes = [String: String]()
        if let password, !password.isEmpty { changes[updated.id] = password }
        try commit(next, passwords: changes)
        showToast("系统设置已保存")
    }

    func deletePassword(for system: SAPSystem) {
        do {
            try commit(systems, deletingPasswords: [system.id])
            showToast("已从加密密码库移除密码")
        } catch {
            if showManagePasswords { manageError = error.localizedDescription }
            else { errorMessage = error.localizedDescription }
        }
    }

    func deleteSystem(_ system: SAPSystem) {
        do {
            try deleteSystems(ids: [system.id])
            showDeleteSystemConfirm = false
            showMenuDeleteSystemConfirm = false
            if menuEditingSystem?.id == system.id {
                menuEditingSystem = nil
            }
            showToast("已删除 \(system.name)")
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    func requestLaunch(_ system: SAPSystem) {
        guard !system.user.isEmpty else {
            errorMessage = "这个系统没有配置 SAP 用户，无法登录。"
            return
        }
        showToast("正在打开 \(system.name)…")
        launchInBackground(system)
    }

    func performLaunch(_ system: SAPSystem) {
        requestLaunch(system)
    }

    private func launchInBackground(_ system: SAPSystem) {
        guard vault.isUnlocked else {
            errorMessage = "密码库已锁定，请先解锁。"
            toast = nil
            return
        }
        guard let password = vault.password(for: system) else {
            passwordDraft = ""
            passwordError = nil
            passwordPrompt = system
            toast = nil
            return
        }

        let store = self
        Task.detached(priority: .userInitiated) {
            do {
                try Launcher.launch(system: system, password: password)
                await MainActor.run {
                    store.markUsed(system)
                    store.showToast("已交给 SAP GUI for Java")
                }
            } catch {
                await MainActor.run {
                    store.errorMessage = error.localizedDescription
                    store.toast = nil
                }
            }
        }
    }

    func moveSystem(id: String, before targetID: String) {
        guard id != targetID,
              let sourceIndex = systems.firstIndex(where: { $0.id == id }),
              let targetIndex = systems.firstIndex(where: { $0.id == targetID }) else { return }
        let movingDown = sourceIndex < targetIndex
        let targetGroup = systems[targetIndex].group
        var source = systems.remove(at: sourceIndex)
        source.group = targetGroup
        guard let targetAfterRemoval = systems.firstIndex(where: { $0.id == targetID }) else { return }
        let insertion = movingDown ? targetAfterRemoval + 1 : targetAfterRemoval
        systems.insert(source, at: min(insertion, systems.count))
        save()
    }

    func beginNewSystem() {
        newName = ""
        newSid = ""
        newHost = ""
        newPort = "3200"
        newClient = ""
        newUser = ""
        newLanguage = "EN"
        newGroup = selectedGroup ?? "其他"
        newRouterHost = ""
        newRouterPort = "3299"
        newPassword = ""
        newError = nil
        showNewSystem = true
    }

    func addSystemFromForm() throws {
        let group = newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "其他"
            : newGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft = ConnectionDraft()
        draft.name = newName
        draft.sid = newSid
        draft.host = newHost
        draft.port = newPort
        draft.client = newClient
        draft.user = newUser
        draft.language = newLanguage
        draft.systemName = newSid
        draft.routerHost = newRouterHost
        draft.routerPort = newRouterPort
        let resolved = try ConnectionResolver.resolve(draft, purpose: .launch, allowEmptyUser: true)
        try ConnectionResolver.validateNewSID(resolved.sid)

        let id = UUID().uuidString
        var system = SAPSystem(
            id: id,
            name: resolved.name,
            sid: resolved.sid,
            host: resolved.host,
            port: resolved.port,
            client: resolved.client,
            user: resolved.user,
            lang: resolved.language,
            systemName: resolved.sid,
            group: group,
            keychainKey: "",
            routerHost: resolved.routerHost,
            routerPort: resolved.routerPort,
            origin: .manual
        )
        system.keychainKey = "com.jt.sapquicklogin.\(id).\(resolved.client.isEmpty ? "default" : resolved.client).\(resolved.user.isEmpty ? "default" : resolved.user)"

        try commit(systems + [system], passwords: newPassword.isEmpty ? [:] : [system.id: newPassword])
        selectedID = system.id
        manageSelectionID = system.id
        showToast("已新增 \(resolved.name)")
    }

    func moveSystemToGroup(id: String, group: String) {
        guard let index = systems.firstIndex(where: { $0.id == id }) else { return }
        var source = systems.remove(at: index)
        source.group = group
        systems.append(source)
        save()
    }

    func beginEditing(_ system: SAPSystem) {
        menuEditingSystem = system
        menuEditName = system.name
        menuEditClient = system.client
        menuEditRouterHost = system.routerHost ?? ""
        menuEditRouterPort = system.routerPort ?? ""
        menuEditUser = system.user
        menuEditLanguage = system.lang
        menuEditPassword = ""
        menuEditError = nil
    }

    func saveMenuEdit() {
        guard let system = menuEditingSystem else { return }
        do {
            try updateSystemSettings(
                for: system,
                name: menuEditName,
                client: menuEditClient,
                routerHost: menuEditRouterHost,
                routerPort: menuEditRouterPort,
                user: menuEditUser,
                language: menuEditLanguage,
                password: menuEditPassword
            )
            menuEditingSystem = nil
            menuEditPassword = ""
            menuEditError = nil
        } catch {
            menuEditError = error.localizedDescription
        }
    }

    func cancelMenuEdit() {
        menuEditingSystem = nil
        menuEditPassword = ""
        menuEditError = nil
    }

    func showToast(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self.toast = nil
        }
    }

    private func markUsed(_ system: SAPSystem) {
        guard let index = systems.firstIndex(where: { $0.id == system.id }) else { return }
        systems[index].lastUsed = Date()
        save()
    }
}
