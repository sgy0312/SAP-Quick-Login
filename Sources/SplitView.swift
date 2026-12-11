import SwiftUI

struct SplitView: View {
    @EnvironmentObject var store: SystemStore
    var searchFocused: FocusState<Bool>.Binding
    var onManage: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
            Rectangle()
                .fill(Theme.line)
                .frame(width: 1)
            VStack(spacing: 0) {
                SearchBar(text: $store.searchText, focused: searchFocused) {
                    if let selected = store.selectedSystem {
                        store.requestLaunch(selected)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)

                GeometryReader { proxy in
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(spacing: 0) {
                            TableHeader()

                            if store.visibleSystems.isEmpty {
                                EmptyState(
                                    title: "这个工作区没有系统",
                                    message: "换一个工作区，或点底部“重新导入”从 SAP GUI 同步。"
                                )
                                .frame(width: store.tableWidth, height: max(0, proxy.size.height - 24))
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 0) {
                                        ForEach(store.visibleSystems) { system in
                                            SystemTableRow(
                                                system: system,
                                                selected: store.selectedSystemIDs.contains(system.id),
                                                onSelect: { store.handleMainRowClick(system) }
                                            )
                                        }
                                    }
                                    .padding(.bottom, 8)
                                }
                                .frame(height: max(0, proxy.size.height - 24))
                            }
                        }
                        .frame(width: store.tableWidth, height: proxy.size.height, alignment: .topLeading)
                    }
                }

                StatusBar(
                    count: store.visibleSystems.count,
                    savedCount: store.visibleSystems.filter(\.isPasswordSaved).count,
                    selectedCount: store.selectionCount,
                    onAdd: { store.beginNewSystem() },
                    onEdit: {
                        if store.selectionCount > 1 {
                            store.beginBatchEdit()
                        } else if let system = store.selectedSystem {
                            store.manageSelectionID = system.id
                            store.showManagePasswords = true
                        }
                    },
                    onCopy: { store.duplicateSelectedSystems() },
                    onDelete: { store.showBatchDeleteConfirm = true },
                    onManage: onManage,
                    onReimport: { store.importFromLandscape() }
                )
            }
            .background(Color.clear)
        }
        .background(Color.clear)
        .task {
            while !Task.isCancelled {
                store.refreshMCPStatus()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

struct SidebarView: View {
    @EnvironmentObject var store: SystemStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("工作区")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.systems.count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.75))
                    .monospacedDigit()
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }

            ScrollView {
                VStack(spacing: 2) {
                    SidebarItem(
                        title: "全部系统",
                        count: store.systems.count,
                        active: store.selectedGroup == nil
                    ) {
                        store.selectedGroup = nil
                    }

                    ForEach(store.orderedGroupNames, id: \.self) { group in
                        SidebarItem(
                            title: group,
                            count: store.groupCounts[group] ?? 0,
                            active: store.selectedGroup == group
                        ) {
                            store.selectedGroup = group
                        }
                    }
                }
                .padding(8)
            }

            Spacer(minLength: 0)

            HStack {
                Text("JavaGUI Services")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.75))
                Spacer()
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        }
        .frame(width: 190)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.42))
    }
}

struct SidebarItem: View {
    let title: String
    let count: Int
    let active: Bool
    var onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                    .foregroundStyle(active ? Theme.accent : Color.secondary.opacity(0.75))
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Theme.accent : Color.primary)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(active ? Theme.accent.opacity(0.75) : Color.secondary.opacity(0.7))
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? Theme.accent.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}

struct TableHeader: View {
    @EnvironmentObject var store: SystemStore

    var body: some View {
        HStack(spacing: 8) {
            Color.clear
                .frame(width: 16)
            Color.clear
                .frame(width: 18)

            ForEach(store.columnOrder) { column in
                headerCell(column)
                    .onDrag {
                        NSItemProvider(object: column.rawValue as NSString)
                    }
                    .onDrop(of: [.text], delegate: ColumnDropDelegate(target: column, store: store))
            }

            Text("MCP")
                .frame(width: store.colMCP, alignment: .center)
        }
        .font(.system(size: 9.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(width: store.tableWidth, height: 24, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func headerCell(_ column: SystemSortColumn) -> some View {
        let width = Binding(
            get: { store.columnWidth(column) },
            set: { store.setColumnWidth($0, for: column) }
        )
        return headerButton(title(for: column), column: column)
            .frame(width: width.wrappedValue, alignment: column == .password ? .center : .leading)
            .overlay(alignment: .trailing) {
                ColumnResizeHandle(width: width, minWidth: minWidth(for: column))
                    .offset(x: 4)
            }
            .zIndex(1)
    }

    private func headerButton(_ title: String, column: SystemSortColumn) -> some View {
        Button {
            store.toggleSort(column)
        } label: {
            HStack(spacing: 1) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if store.sortColumn == column {
                    Image(systemName: store.sortAscending ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                        .font(.system(size: 5, weight: .bold))
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(store.sortColumn == column ? Theme.accent : Color.secondary)
        .help("点击按\(title)排序；拖动列名调整顺序；拖动分隔线调整宽度")
    }

    private func title(for column: SystemSortColumn) -> String {
        switch column {
        case .name: return "系统"
        case .sid: return "SID"
        case .client: return "客户端"
        case .server: return "服务器"
        case .user: return "用户"
        case .language: return "语言"
        case .password: return "密码"
        }
    }

    private func minWidth(for column: SystemSortColumn) -> CGFloat {
        switch column {
        case .name: return 80
        case .sid: return 24
        case .client: return 30
        case .server: return 50
        case .user: return 30
        case .language: return 24
        case .password: return 24
        }
    }
}

struct ColumnDropDelegate: DropDelegate {
    let target: SystemSortColumn
    let store: SystemStore

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? String,
                  let column = SystemSortColumn(rawValue: raw) else { return }
            Task { @MainActor in
                store.moveColumn(column, after: target)
            }
        }
        return true
    }
}

struct ColumnResizeHandle: View {
    @Binding var width: CGFloat
    let minWidth: CGFloat
    @GestureState private var startWidth: CGFloat?

    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.16))
            .frame(width: 1)
            .frame(width: 8)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .updating($startWidth) { _, state, _ in
                        if state == nil { state = width }
                    }
                    .onChanged { value in
                        guard let startWidth else { return }
                        width = max(minWidth, startWidth + value.translation.width)
                    }
            )
    }
}

struct SystemTableRow: View {
    @EnvironmentObject var store: SystemStore
    let system: SAPSystem
    let selected: Bool
    var onSelect: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                store.toggleSelection(system)
            } label: {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(selected ? Color.white : Color.secondary.opacity(0.65))
            }
            .buttonStyle(.plain)
            .frame(width: 16)
            .help(selected ? "取消选择" : "选择")

            if store.hoveredRowID == system.id {
                Button {
                    MenuBarEditWindowController.shared.show(system: system, store: store)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(selected ? Color.white.opacity(0.9) : Color.secondary)
                }
                .buttonStyle(.plain)
                .frame(width: 18)
                .help("修改 \(system.name)")
            } else {
                Color.clear.frame(width: 18)
            }

            ForEach(store.columnOrder) { column in
                columnCell(column)
            }

            let mcpLabel = store.mcpLabel(for: system)
            Button {
                store.syncMCP(for: system)
            } label: {
                Text(mcpLabel)
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)
                    .foregroundStyle(selected ? Color.white : Theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(selected ? Color.white.opacity(0.16) : Theme.accent.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .frame(width: store.colMCP)
            .accessibilityLabel("\(system.name)，同步到 DSH")
            .accessibilityValue(mcpLabel)
            .help("同步到 DSH · \(mcpLabel)")
            .contextMenu {
                Button("连接设置") { store.syncMCP(for: system, review: true) }
                if store.mcpConnections[MCPConnection.key(for: system.id)] != nil {
                    Button("取消同步") { store.disconnectMCP(for: system) }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(width: store.tableWidth, alignment: .leading)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
        .background(selected ? Theme.accent : Color.clear)
        .onHover { hovering in
            store.hoveredRowID = hovering ? system.id : (store.hoveredRowID == system.id ? nil : store.hoveredRowID)
        }
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            ConnectionCopyActions(system: system)
        }
        .help("单击选择，双击登录 \(system.name)")
    }

    @ViewBuilder
    private func columnCell(_ column: SystemSortColumn) -> some View {
        let textColor = selected ? Color.white : Color.primary
        let secondaryColor = selected ? Color.white.opacity(0.76) : Color.secondary

        switch column {
        case .name:
            Text(system.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(textColor)
                .lineLimit(1)
                .frame(width: store.columnWidth(.name), alignment: .leading)
        case .sid:
            Text(system.sid)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(secondaryColor)
                .frame(width: store.columnWidth(.sid), alignment: .leading)
        case .client:
            Text(system.clientLabel)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .frame(width: store.columnWidth(.client), alignment: .leading)
        case .server:
            Text(system.server)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .lineLimit(1)
                .frame(width: store.columnWidth(.server), alignment: .leading)
        case .user:
            Text(system.displayUser)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .lineLimit(1)
                .frame(width: store.columnWidth(.user), alignment: .leading)
        case .language:
            Text(system.lang)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(secondaryColor)
                .frame(width: store.columnWidth(.language), alignment: .leading)
        case .password:
            KeyStatusIcon(saved: system.isPasswordSaved, selected: selected, size: 11)
                .frame(width: store.columnWidth(.password))
        }
    }
}
