import SwiftUI

private final class MCPPopoverState: ObservableObject {
    @Published var isPresented = false
}

// Measure once per viewport. Header, rows and empty state use the same dimensions.
struct SystemTableLayout {
    let tableWidth: CGFloat
    private let widths: [SystemSortColumn: CGFloat]

    init(available: CGFloat, custom: [SystemSortColumn: CGFloat], mcpWidth: CGFloat) {
        var values: [SystemSortColumn: CGFloat] = [
            .name: 123, .sid: 34, .client: 38, .server: 100,
            .user: 52, .language: 28, .password: 28
        ]
        values.merge(custom) { _, manual in manual }
        // Checkbox, edit button, MCP, inter-column spacing and outer padding.
        let fixed = 16 + 18 + mcpWidth + CGFloat(values.count + 2) * 8 + 28
        let base = fixed + values.values.reduce(0, +)
        tableWidth = max(base, available)
        let flexible: [(SystemSortColumn, CGFloat)] = [(.name, 45), (.server, 35), (.user, 20)]
        let automatic = flexible.filter { custom[$0.0] == nil }
        // When all three widths are explicit, let the name column absorb any surplus.
        let targets = automatic.isEmpty ? [(.name, CGFloat(1))] : automatic
        var extra = tableWidth - base
        var weight = targets.reduce(CGFloat.zero) { $0 + $1.1 }
        for (column, share) in targets {
            let delta = weight == share ? extra : (extra * share / weight).rounded(.down)
            values[column, default: 0] += delta
            extra -= delta
            weight -= share
        }
        widths = values
    }

    func columnWidth(_ column: SystemSortColumn) -> CGFloat { widths[column, default: 0] }
}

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
                    let layout = store.tableLayout(available: proxy.size.width)
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(spacing: 0) {
                            TableHeader(layout: layout)

                            if store.visibleSystems.isEmpty {
                                EmptyState(
                                    title: "这个工作区没有系统",
                                    message: "换一个工作区，或点底部“重新导入”从 SAP GUI 同步。"
                                )
                                .frame(width: layout.tableWidth, height: max(0, proxy.size.height - 24))
                            } else {
                                ScrollViewReader { scroller in
                                    ScrollView {
                                        LazyVStack(spacing: 0) {
                                            ForEach(store.visibleSystems) { system in
                                                SystemTableRow(
                                                    layout: layout,
                                                    system: system,
                                                    selected: store.selectedSystemIDs.contains(system.id),
                                                    onSelect: { store.handleMainRowClick(system) }
                                                )
                                                .id(system.id)
                                            }
                                        }
                                        .padding(.bottom, 8)
                                    }
                                    .frame(height: max(0, proxy.size.height - 24))
                                    .onChange(of: store.selectedSystem?.id) { _, id in
                                        guard let id else { return }
                                        withAnimation(.easeOut(duration: 0.12)) {
                                            scroller.scrollTo(id, anchor: nil)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(width: layout.tableWidth, height: proxy.size.height, alignment: .topLeading)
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
                    onReimport: { store.requestImportFromLandscape() }
                )
            }
            .background(Color.clear)
        }
        .background(Color.clear)
    }
}

struct SidebarView: View {
    @EnvironmentObject var store: SystemStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("工作区")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Theme.detail)
                Spacer()
                Text("\(store.systems.count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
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
                    .foregroundStyle(Theme.detail)
                Spacer()
            }
            .padding(.horizontal, 13)
            .frame(height: 34)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        }
        .frame(width: 190)
        .background(Theme.searchBackground.opacity(0.42))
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
                    .foregroundStyle(active ? Theme.accent : Theme.detail)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? Theme.accent : Theme.text)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(active ? Theme.accent : Theme.detail)
                    .monospacedDigit()
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(active ? Theme.selection : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}

struct TableHeader: View {
    let layout: SystemTableLayout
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
        .foregroundStyle(Theme.detail)
        .padding(.horizontal, 14)
        .frame(width: layout.tableWidth, height: 24, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func headerCell(_ column: SystemSortColumn) -> some View {
        let width = Binding(
            get: { layout.columnWidth(column) },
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
        .foregroundStyle(store.sortColumn == column ? Theme.accent : Theme.detail)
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
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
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
    let layout: SystemTableLayout
    @EnvironmentObject var store: SystemStore
    let system: SAPSystem
    let selected: Bool
    var onSelect: () -> Void
    @StateObject private var mcpPopover = MCPPopoverState()

    var body: some View {
        HStack(spacing: 8) {
            Button {
                store.toggleSelection(system)
            } label: {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(selected ? Theme.accent : Theme.detail)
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
                        .foregroundStyle(Theme.detail)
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

            let mcpState = store.mcpDisplayState(for: system)
            let mcpLabel = mcpState.title
            Button {
                if mcpState == .notSynced { store.syncMCP(for: system, review: true) }
                else { mcpPopover.isPresented = true }
            } label: {
                MCPIndicator(state: mcpState)
                    .frame(width: store.colMCP, height: 24)
                    .background(RoundedRectangle(cornerRadius: 5).fill(mcpState == .notSynced ? Theme.searchBackground : Color.clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(width: store.colMCP)
            .accessibilityLabel("\(system.name)，同步到 DSH")
            .accessibilityValue(mcpLabel)
            .help("同步到 DSH · \(mcpLabel)")
            .popover(isPresented: $mcpPopover.isPresented, arrowEdge: .bottom) {
                MCPStatusView(system: system)
                    .environmentObject(store)
            }
            .contextMenu {
                Button("连接设置") { store.syncMCP(for: system, review: true) }
                if store.mcpConnections[MCPConnection.key(for: system.id)] != nil {
                    Button("取消同步") { store.disconnectMCP(for: system) }
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(width: layout.tableWidth, alignment: .leading)
        .frame(minHeight: 40)
        .contentShape(Rectangle())
        .background(RowSelection(selected: selected))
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
        let textColor = Theme.text
        let secondaryColor = Theme.detail

        switch column {
        case .name:
            HStack(spacing: 4) {
                Text(system.name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(textColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(system.name)
                if system.displayOrigin != .sapGUI {
                    SourceMark(origin: system.displayOrigin)
                }
            }
            .frame(width: layout.columnWidth(.name), alignment: .leading)
        case .sid:
            Text(system.sid)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(secondaryColor)
                .frame(width: layout.columnWidth(.sid), alignment: .leading)
        case .client:
            Text(system.clientLabel)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .frame(width: layout.columnWidth(.client), alignment: .leading)
        case .server:
            Text(system.server)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .lineLimit(1)
                .frame(width: layout.columnWidth(.server), alignment: .leading)
        case .user:
            Text(system.displayUser)
                .font(.system(size: 10.5))
                .foregroundStyle(secondaryColor)
                .lineLimit(1)
                .frame(width: layout.columnWidth(.user), alignment: .leading)
        case .language:
            Text(system.lang)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(secondaryColor)
                .frame(width: layout.columnWidth(.language), alignment: .leading)
        case .password:
            KeyStatusIcon(saved: system.isPasswordSaved, size: 11)
                .frame(width: layout.columnWidth(.password))
        }
    }
}
