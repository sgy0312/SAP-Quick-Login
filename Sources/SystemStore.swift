import Foundation
import Combine
import AppKit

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
    @Published var colSystem: CGFloat = 123
    @Published var colSID: CGFloat = 34
    @Published var colClient: CGFloat = 38
    @Published var colServer: CGFloat = 100
    @Published var colUser: CGFloat = 52
    @Published var colLanguage: CGFloat = 28
    @Published var colPassword: CGFloat = 28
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
    @Published private(set) var mcpStatus: [String: String] = [:]
    @Published private(set) var mcpBridgeOnline = false

    static let shared = SystemStore()

    private let storeURL: URL
    private var toastTask: Task<Void, Never>?

    init() {
        let savedLayout = UserDefaults.standard.string(forKey: "layout")
        let chosenLayout = AppLayout(rawValue: savedLayout ?? "") ?? .split
        layout = chosenLayout
        UserDefaults.standard.set(chosenLayout.rawValue, forKey: "layout")

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = appSupport.appendingPathComponent("SAPQuickLogin", isDirectory: true)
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

    func columnWidth(_ column: SystemSortColumn) -> CGFloat {
        switch column {
        case .name: return colSystem
        case .sid: return colSID
        case .client: return colClient
        case .server: return colServer
        case .user: return colUser
        case .language: return colLanguage
        case .password: return colPassword
        }
    }

    func setColumnWidth(_ width: CGFloat, for column: SystemSortColumn) {
        switch column {
        case .name: colSystem = width
        case .sid: colSID = width
        case .client: colClient = width
        case .server: colServer = width
        case .user: colUser = width
        case .language: colLanguage = width
        case .password: colPassword = width
        }
    }

    func moveColumn(_ source: SystemSortColumn, after target: SystemSortColumn) {
        guard source != target,
              let sourceIndex = columnOrder.firstIndex(of: source) else { return }
        let column = columnOrder.remove(at: sourceIndex)
        let targetIndex = columnOrder.firstIndex(of: target) ?? columnOrder.count - 1
        columnOrder.insert(column, at: min(targetIndex + 1, columnOrder.count))
    }

    var tableWidth: CGFloat {
        16 + 18 + columnOrder.reduce(0) { $0 + columnWidth($1) } + colMCP + CGFloat(2 + columnOrder.count) * 8 + 28
    }

    var selectedSystem: SAPSystem? {
        systems.first { $0.id == selectedID }
    }

    var selectedSystems: [SAPSystem] {
        systems.filter { selectedSystemIDs.contains($0.id) }
    }

    var selectionCount: Int { selectedSystemIDs.count }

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
        let files = MCPBridgeFiles.local
        if let connections = try? files.connections(), connections != mcpConnections {
            mcpConnections = connections
        }
        let status = files.status()
        if mcpBridgeOnline != (status != nil) { mcpBridgeOnline = status != nil }
        let states = mcpConnections.reduce(into: [String: String]()) { result, pair in
            let entry = status?.entries[pair.key]
            if entry?.revision == pair.value.revision { result[pair.key] = entry?.state }
        }
        if states != mcpStatus { mcpStatus = states }
    }

    func mcpLabel(for system: SAPSystem) -> String {
        let key = MCPConnection.key(for: system.id)
        guard let previous = mcpConnections[key] else { return "MCP" }
        guard previous.source == MCPSource(system) else { return "待确认" }
        guard system.isPasswordSaved else { return "待补凭据" }
        guard mcpBridgeOnline else { return "等待 DSH" }
        switch mcpStatus[key] {
        case "connected": return "已同步"
        case "credential": return "待补凭据"
        case "failed": return "连接失败"
        default: return "同步中"
        }
    }

    func syncMCP(for system: SAPSystem, review: Bool = false) {
        refreshMCPStatus()
        let previous = mcpConnections[MCPConnection.key(for: system.id)]
        guard !review, let previous, previous.source == MCPSource(system) else {
            mcpForm = MCPForm(system: system, previous: previous)
            return
        }
        do {
            try saveMCP(for: system, url: previous.url, client: previous.client)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func saveMCP(for system: SAPSystem, url: String, client: String) throws {
        guard let current = systems.first(where: { $0.id == system.id }), MCPSource(current) == MCPSource(system) else {
            throw MCPSyncError.needsReview
        }
        guard !current.user.isEmpty else { throw MCPSyncError.missingUser }
        let client = client.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = MCPConnection.validatedURL(url), MCPConnection.validClient(client),
              current.client.isEmpty || current.client == client else { throw MCPSyncError.invalidConnection }
        let files = MCPBridgeFiles.local
        var connections = try files.connections()
        let key = MCPConnection.key(for: current.id)
        let connection = MCPConnection(system: current, url: url, client: client, existingName: connections[key]?.name)
        _ = try connection.environment(rfcLibrary: current.routerHost?.isEmpty == false ? MCPLauncher.rfcLibrary : nil)
        connections[key] = connection
        try files.save(connections)
        refreshMCPStatus()
        if !current.isPasswordSaved {
            showToast("已保存同步设置，请为该系统补充密码后再点 MCP")
        } else {
            showToast(mcpBridgeOnline ? "正在同步到 DSH" : "已保存同步设置，等待 DSH 插件")
        }
    }

    func disconnectMCP(for system: SAPSystem) {
        do {
            let files = MCPBridgeFiles.local
            var connections = try files.connections()
            guard connections.removeValue(forKey: MCPConnection.key(for: system.id)) != nil else { return }
            try files.save(connections)
            refreshMCPStatus()
            showToast("已取消 MCP 同步")
        } catch {
            errorMessage = error.localizedDescription
        }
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
        let language = batchLanguage.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let routerHost = batchRouterHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let routerPort = batchRouterPort.trimmingCharacters(in: .whitespacesAndNewlines)

        guard client.isEmpty || (client.count == 3 && client.allSatisfy(\.isNumber)) else {
            batchError = "客户端请填三位数字，或留空表示不修改。"
            return
        }
        guard language.isEmpty || language.count == 2 else {
            batchError = "登录语言请填两位，例如 EN、ZH，或留空表示不修改。"
            return
        }
        guard routerHost.isEmpty || (!routerPort.isEmpty && routerPort.allSatisfy(\.isNumber)) else {
            batchError = "SAProuter 端口必须是数字。"
            return
        }

        for index in systems.indices where selectedSystemIDs.contains(systems[index].id) {
            let old = systems[index]
            var updated = old
            if !group.isEmpty { updated.group = group }
            if !client.isEmpty { updated.client = client }
            if !language.isEmpty { updated.lang = language }
            if !routerHost.isEmpty {
                updated.routerHost = routerHost
                updated.routerPort = routerPort.isEmpty ? "3299" : routerPort
            }
            if updated.credentialKey != old.credentialKey {
                if let password = PasswordVault.shared.password(for: old) {
                    try? PasswordVault.shared.savePassword(password, for: updated)
                    PasswordVault.shared.deletePassword(for: old)
                }
            }
            systems[index] = updated
        }
        save()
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
            try PasswordVault.shared.copyPasswords(for: copies) {
                try persistSystems(updated)
            }
            systems = updated
            selectedSystemIDs = Set(copies.map { $0.copy.id })
            selectedID = first.copy.id
            showToast(copies.count == 1 ? "已复制 \(first.copy.name)" : "已复制 \(copies.count) 个系统")
        } catch {
            errorMessage = "复制失败。\(error.localizedDescription)"
        }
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
        for system in systems where ids.contains(system.id) {
            PasswordVault.shared.deletePassword(for: system)
        }
        systems.removeAll { ids.contains($0.id) }
        selectedSystemIDs = []
        selectedID = systems.first?.id
        if let manageSelectionID, ids.contains(manageSelectionID) {
            self.manageSelectionID = systems.first?.id
        }
        save()
        refreshPasswordFlags()
        showBatchDeleteConfirm = false
        showToast("已删除 \(ids.count) 个系统")
    }

    func ensureSelectionVisible() {
        let visible = visibleSystems
        if let selectedID, visible.contains(where: { $0.id == selectedID }) { return }
        selectedID = visible.first?.id
    }

    func hasPassword(for system: SAPSystem) -> Bool {
        PasswordVault.shared.hasPassword(for: system)
    }

    func load() {
        if let data = try? Data(contentsOf: storeURL),
           let decoded = try? JSONDecoder().decode([SAPSystem].self, from: data),
           !decoded.isEmpty {
            systems = decoded
            refreshPasswordFlags()
        } else {
            importFromLandscape(silent: true)
        }

    }

    func importFromLandscape(silent: Bool = false) {
        do {
            let imported = try LandscapeImporter.load()
            let previous = Dictionary(uniqueKeysWithValues: systems.map { ($0.id, $0) })
            let importedIDs = Set(imported.map(\.id))
            let localCopies = systems.filter { $0.isLocalCopy == true && !importedIDs.contains($0.id) }
            systems = imported.map { item in
                var updated = item
                if let old = previous[item.id] {
                    updated.name = old.name
                    updated.client = old.client
                    if let oldRouterHost = old.routerHost, !oldRouterHost.isEmpty {
                        updated.routerHost = oldRouterHost
                        updated.routerPort = old.routerPort
                    }
                    updated.lastUsed = old.lastUsed
                }
                updated.isPasswordSaved = PasswordVault.shared.hasPassword(for: item)
                return updated
            } + localCopies
            if let selectedID, !systems.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
            if let selectedGroup, !systems.contains(where: { $0.group == selectedGroup }) {
                self.selectedGroup = nil
            }
            save()
            if !silent {
                showToast("已从 SAP GUI 导入 \(systems.count) 个系统")
            }
        } catch {
            if !silent {
                errorMessage = error.localizedDescription
            }
        }
    }

    func save() {
        try? persistSystems(systems)
    }

    private func persistSystems(_ values: [SAPSystem]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(values).write(to: storeURL, options: .atomic)
    }

    func refreshPasswordFlags() {
        for index in systems.indices {
            systems[index].isPasswordSaved = PasswordVault.shared.hasPassword(for: systems[index])
        }
    }

    func migrateKeychainIfNeeded() {
        guard PasswordVault.shared.isUnlocked else { return }
        for system in systems {
            guard PasswordVault.shared.password(for: system) == nil,
                  KeychainStore.hasPassword(for: system),
                  let legacyPassword = KeychainStore.password(for: system) else { continue }
            try? PasswordVault.shared.savePassword(legacyPassword, for: system)
            KeychainStore.deletePassword(for: system)
        }
        refreshPasswordFlags()
    }

    func savePassword(_ password: String, for system: SAPSystem) throws {
        try PasswordVault.shared.savePassword(password, for: system)
        refreshPasswordFlags()
        showToast("密码已保存到加密密码库")
    }

    func updateSystemSettings(for system: SAPSystem, name: String, client: String, routerHost: String, routerPort: String, user: String, language: String, password: String?) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedClient = client.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRouterHost = routerHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedRouterPort = routerPort.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedUser = user.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmedName.isEmpty else {
            throw NSError(domain: "SAPQuickLogin", code: 3, userInfo: [NSLocalizedDescriptionKey: "显示名称不能为空。"])
        }
        guard trimmedClient.isEmpty || (trimmedClient.count == 3 && trimmedClient.allSatisfy(\.isNumber)) else {
            throw NSError(domain: "SAPQuickLogin", code: 4, userInfo: [NSLocalizedDescriptionKey: "客户端请填三位数字，例如 800；留空表示默认。"])
        }
        guard trimmedRouterHost.isEmpty || !trimmedRouterPort.isEmpty else {
            throw NSError(domain: "SAPQuickLogin", code: 5, userInfo: [NSLocalizedDescriptionKey: "填写 SAProuter 地址时，端口不能为空（默认 3299）。"])
        }
        guard trimmedRouterPort.isEmpty || trimmedRouterPort.allSatisfy(\.isNumber) else {
            throw NSError(domain: "SAPQuickLogin", code: 6, userInfo: [NSLocalizedDescriptionKey: "SAProuter 端口必须是数字。"])
        }
        guard !trimmedUser.isEmpty else {
            throw NSError(domain: "SAPQuickLogin", code: 1, userInfo: [NSLocalizedDescriptionKey: "SAP 用户不能为空。"])
        }
        guard trimmedLanguage.count == 2 else {
            throw NSError(domain: "SAPQuickLogin", code: 2, userInfo: [NSLocalizedDescriptionKey: "登录语言请填两位代码，例如 EN、ZH、DE。"])
        }
        guard let index = systems.firstIndex(where: { $0.id == system.id }) else { return }
        let previous = systems[index]
        var updated = previous
        updated.name = trimmedName
        updated.client = trimmedClient
        updated.routerHost = trimmedRouterHost.isEmpty ? nil : trimmedRouterHost
        updated.routerPort = trimmedRouterHost.isEmpty ? nil : (trimmedRouterPort.isEmpty ? "3299" : trimmedRouterPort)
        updated.user = trimmedUser
        updated.lang = trimmedLanguage
        updated.keychainKey = updated.credentialKey

        do {
            if let password, !password.isEmpty {
                try PasswordVault.shared.savePassword(password, for: updated)
                if previous.credentialKey != updated.credentialKey {
                    PasswordVault.shared.deletePassword(for: previous)
                }
            } else if previous.credentialKey != updated.credentialKey,
                      let existingPassword = PasswordVault.shared.password(for: previous) {
                try PasswordVault.shared.savePassword(existingPassword, for: updated)
                PasswordVault.shared.deletePassword(for: previous)
            }
            systems[index] = updated
            save()
            refreshPasswordFlags()
            showToast("系统设置已保存")
        } catch {
            systems[index] = previous
            throw error
        }
    }

    func deletePassword(for system: SAPSystem) {
        PasswordVault.shared.deletePassword(for: system)
        refreshPasswordFlags()
        do {
            let files = MCPBridgeFiles.local
            var connections = try files.connections()
            let key = MCPConnection.key(for: system.id)
            if connections[key] != nil {
                connections[key]?.revision = UUID().uuidString
                try files.save(connections)
                refreshMCPStatus()
            }
            showToast("已从加密密码库移除密码")
        } catch {
            errorMessage = "无法刷新 DSH 的 MCP 连接。\(error.localizedDescription)"
        }
    }

    func deleteSystem(_ system: SAPSystem) {
        guard let index = systems.firstIndex(where: { $0.id == system.id }) else { return }
        PasswordVault.shared.deletePassword(for: system)
        systems.remove(at: index)
        showDeleteSystemConfirm = false
        showMenuDeleteSystemConfirm = false
        if menuEditingSystem?.id == system.id {
            menuEditingSystem = nil
        }

        selectedSystemIDs.remove(system.id)
        if selectedID == system.id {
            selectedID = selectedSystemIDs.first ?? systems.first?.id
        }
        if manageSelectionID == system.id {
            manageSelectionID = systems.first?.id
        }
        if let selectedGroup, !systems.contains(where: { $0.group == selectedGroup }) {
            self.selectedGroup = nil
        }
        save()
        refreshPasswordFlags()
        showToast("已删除 \(system.name)")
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
        guard PasswordVault.shared.isUnlocked else {
            errorMessage = "密码库已锁定，请先解锁。"
            toast = nil
            return
        }
        guard let password = PasswordVault.shared.password(for: system) else {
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
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sid = newSid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let host = newHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = newPort.trimmingCharacters(in: .whitespacesAndNewlines)
        let client = newClient.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = newUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let language = (newLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "EN" : newLanguage.trimmingCharacters(in: .whitespacesAndNewlines)).uppercased()
        let group = newGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "其他" : newGroup.trimmingCharacters(in: .whitespacesAndNewlines)
        let routerHost = newRouterHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let routerPort = newRouterPort.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !name.isEmpty else { throw NSError(domain: "SAPQuickLogin", code: 20, userInfo: [NSLocalizedDescriptionKey: "显示名称不能为空。"]) }
        guard !sid.isEmpty else { throw NSError(domain: "SAPQuickLogin", code: 21, userInfo: [NSLocalizedDescriptionKey: "SID 不能为空。"]) }
        guard !host.isEmpty else { throw NSError(domain: "SAPQuickLogin", code: 22, userInfo: [NSLocalizedDescriptionKey: "服务器地址不能为空。"]) }
        guard !port.isEmpty, port.allSatisfy(\.isNumber) else { throw NSError(domain: "SAPQuickLogin", code: 23, userInfo: [NSLocalizedDescriptionKey: "服务器端口必须是数字。"]) }
        guard client.isEmpty || (client.count == 3 && client.allSatisfy(\.isNumber)) else { throw NSError(domain: "SAPQuickLogin", code: 24, userInfo: [NSLocalizedDescriptionKey: "客户端请填三位数字，或留空。"]) }
        guard language.count == 2 else { throw NSError(domain: "SAPQuickLogin", code: 25, userInfo: [NSLocalizedDescriptionKey: "登录语言请填两位，例如 EN、ZH。"]) }
        guard routerHost.isEmpty || (!routerPort.isEmpty && routerPort.allSatisfy(\.isNumber)) else { throw NSError(domain: "SAPQuickLogin", code: 26, userInfo: [NSLocalizedDescriptionKey: "SAProuter 端口必须是数字，默认 3299。"]) }

        let id = UUID().uuidString
        var system = SAPSystem(
            id: id,
            name: name,
            sid: sid,
            host: host,
            port: port,
            client: client,
            user: user,
            lang: language,
            systemName: sid,
            group: group,
            keychainKey: "",
            routerHost: routerHost.isEmpty ? nil : routerHost,
            routerPort: routerHost.isEmpty ? nil : (routerPort.isEmpty ? "3299" : routerPort)
        )
        system.keychainKey = "com.jt.sapquicklogin.\(id).\(client.isEmpty ? "default" : client).\(user.isEmpty ? "default" : user)"

        if !newPassword.isEmpty {
            try PasswordVault.shared.savePassword(newPassword, for: system)
        }
        systems.append(system)
        selectedID = system.id
        manageSelectionID = system.id
        save()
        refreshPasswordFlags()
        showToast("已新增 \(name)")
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
