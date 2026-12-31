import SwiftUI

struct CompactView: View {
    @EnvironmentObject var store: SystemStore
    var searchFocused: FocusState<Bool>.Binding
    var onManage: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SearchBar(text: $store.searchText, focused: searchFocused) {
                if let selected = store.selectedSystem {
                    store.requestLaunch(selected)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 10)

            if store.filteredGroups.isEmpty {
                EmptyState(
                    title: "没有找到系统",
                    message: "试试系统名、SID 或服务器地址。也可以点底部“重新导入”从 SAP GUI 同步。"
                )
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(store.filteredGroups) { group in
                                GroupHeaderView(
                                    name: group.name,
                                    count: group.systems.count,
                                    collapsed: store.collapsedGroups.contains(group.name)
                                ) {
                                    if store.collapsedGroups.contains(group.name) {
                                        store.collapsedGroups.remove(group.name)
                                    } else {
                                        store.collapsedGroups.insert(group.name)
                                    }
                                }

                                if !store.collapsedGroups.contains(group.name) {
                                    ForEach(group.systems) { system in
                                        CompactRow(
                                            system: system,
                                            selected: store.selectedSystemIDs.contains(system.id),
                                            onSelect: { store.handleMainRowClick(system) }
                                        )
                                        .id(system.id)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 8)
                    }
                    .onChange(of: store.selectedSystem?.id) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            scroller.scrollTo(id, anchor: nil)
                        }
                    }
                }
            }

            StatusBar(
                count: store.systems.count,
                savedCount: store.savedCount,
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
}

struct GroupHeaderView: View {
    let name: String
    let count: Int
    let collapsed: Bool
    var onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.detail)
                    .rotationEffect(.degrees(collapsed ? -90 : 0))
                    .frame(width: 11)
                Text(name)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.detail)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                    .monospacedDigit()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Theme.window.opacity(0.18))
    }
}

struct CompactRow: View {
    @EnvironmentObject private var store: SystemStore
    let system: SAPSystem
    let selected: Bool
    var onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SIDBadge(sid: system.sid, selected: selected)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(system.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(system.name)
                    if system.displayOrigin != .sapGUI {
                        SourceMark(origin: system.displayOrigin)
                    }
                }
                Text("\(system.sidClient) · \(system.server) · \(system.displayUser) · \(system.lang)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.detail)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            let state = store.mcpDisplayState(for: system)
            if state != .notSynced {
                MCPIndicator(state: state)
                    .help("\(state.title) · \(store.mcpDSHStatusText(for: system))")
            }
            KeyStatusIcon(saved: system.isPasswordSaved)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .background(RowSelection(selected: selected))
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            ConnectionCopyActions(system: system)
        }
        .help("单击选择，双击登录 \(system.name)")
    }
}
