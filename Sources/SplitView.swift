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
                    onDelete: { store.showBatchDeleteConfirm = true },
                    onManage: onManage,
                    onReimport: { store.importFromLandscape() }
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
            headerCell("系统", column: .name, width: $store.colSystem, minWidth: 80)
            headerCell("SID", column: .sid, width: $store.colSID, minWidth: 24)
            headerCell("客户端", column: .client, width: $store.colClient, minWidth: 30)
            headerCell("服务器", column: .server, width: $store.colServer, minWidth: 50)
            headerCell("用户", column: .user, width: $store.colUser, minWidth: 30)
            headerCell("语言", column: .language, width: $store.colLanguage, minWidth: 24)
            headerCell("密码", column: .password, width: $store.colPassword, minWidth: 24, alignment: .center)
        }
        .font(.system(size: 9.5, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(width: store.tableWidth, height: 24, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func headerCell(
        _ title: String,
        column: SystemSortColumn,
        width: Binding<CGFloat>,
        minWidth: CGFloat,
        alignment: Alignment = .leading
    ) -> some View {
        headerButton(title, column: column)
            .frame(width: width.wrappedValue, alignment: alignment)
            .overlay(alignment: .trailing) {
                ColumnResizeHandle(width: width, minWidth: minWidth)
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
        .help("按\(title)排序；拖动分隔线调整列宽")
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

            Text(system.name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .lineLimit(1)
                .frame(width: store.colSystem, alignment: .leading)
            Text(system.sid)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(selected ? Color.white.opacity(0.76) : Color.secondary)
                .frame(width: store.colSID, alignment: .leading)
            Text(system.clientLabel)
                .font(.system(size: 10.5))
                .foregroundStyle(selected ? Color.white.opacity(0.76) : Color.secondary)
                .frame(width: store.colClient, alignment: .leading)
            Text(system.server)
                .font(.system(size: 10.5))
                .foregroundStyle(selected ? Color.white.opacity(0.76) : Color.secondary)
                .lineLimit(1)
                .frame(width: store.colServer, alignment: .leading)
            Text(system.displayUser)
                .font(.system(size: 10.5))
                .foregroundStyle(selected ? Color.white.opacity(0.76) : Color.secondary)
                .lineLimit(1)
                .frame(width: store.colUser, alignment: .leading)
            Text(system.lang)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(selected ? Color.white.opacity(0.76) : Color.secondary)
                .frame(width: store.colLanguage, alignment: .leading)
            KeyStatusIcon(saved: system.isPasswordSaved, selected: selected, size: 11)
                .frame(width: store.colPassword)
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
        .help("单击选择，双击登录 \(system.name)")
    }
}
