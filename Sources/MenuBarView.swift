import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct MenuBarView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var vault = PasswordVault.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            GlassShelfBackground(cornerRadius: 16)
            Theme.window.opacity(ShelfGlass.reduceTransparency ? 1 : 0.92)
            if !vault.isUnlocked {
                VaultGateView(vault: vault, store: store, compact: true)
                    .frame(width: 380, height: 420)
            } else {
                unlockedContent
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .modifier(WindowKeyNavigation(
            isActive: vault.isUnlocked,
            onFocusSearch: { searchFocused = true },
            onMove: { store.moveMenuBarSelection(by: $0) },
            onReturn: {
                guard let id = store.menuBarSelectedID,
                      let selected = store.systems.first(where: { $0.id == id }) else { return false }
                launchFromMenuBar(selected)
                return true
            },
            onEscape: {
                if !store.searchText.isEmpty {
                    store.searchText = ""
                    return true
                }
                if store.menuBarSelectedID != nil {
                    store.menuBarSelectedID = nil
                    return true
                }
                return false
            }
        ))
    }

    private var unlockedContent: some View {
        VStack(spacing: 0) {
            Text("SAP 快捷登录")
                .foregroundStyle(Theme.text)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 40)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }

            SearchBar(text: $store.searchText, focused: $searchFocused) {
                if let id = store.menuBarSelectedID,
                   let selected = store.systems.first(where: { $0.id == id }) {
                    launchFromMenuBar(selected)
                }
            }
            .padding(.horizontal, 11)
            .padding(.top, 9)
            .padding(.bottom, 7)

            if store.menuBarGroups.isEmpty {
                EmptyState(
                    title: "没有找到系统",
                    message: "试试系统名、SID 或服务器地址。"
                )
            } else {
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(store.menuBarGroups) { group in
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
                                .onDrop(of: [.text], delegate: MenuBarGroupDropDelegate(group: group.name, store: store))

                                if !store.collapsedGroups.contains(group.name) {
                                    ForEach(group.systems) { system in
                                        MenuBarRow(system: system, selected: store.menuBarSelectedID == system.id)
                                        .overlay(alignment: .top) {
                                            if store.dropTargetSystemID == system.id {
                                                Rectangle()
                                                    .fill(Theme.accent)
                                                    .frame(height: 2)
                                            }
                                        }
                                        .help("拖拽调整顺序")
                                        .onDrag {
                                            store.draggingSystemID = system.id
                                            return NSItemProvider(object: system.id as NSString)
                                        }
                                        .onDrop(
                                            of: [.text],
                                            delegate: MenuBarDropDelegate(target: system, store: store)
                                        )
                                        .onTapGesture {
                                            handleRowClick(system)
                                        }
                                        .transaction { transaction in
                                            transaction.animation = nil
                                        }
                                        .contextMenu {
                                            ConnectionCopyActions(system: system)
                                            Divider()
                                            Button("修改") {
                                                store.menuBarSelectedID = system.id
                                                MenuBarEditWindowController.shared.show(system: system, store: store)
                                            }
                                            Button("删除", role: .destructive) {
                                                store.menuBarSelectedID = system.id
                                                store.showDeleteSystemConfirm = false
                                                store.showMenuDeleteSystemConfirm = true
                                            }
                                        }
                                        .id(system.id)
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 6)
                    }
                    .onChange(of: store.menuBarSelectedID) { _, id in
                        guard let id else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            scroller.scrollTo(id, anchor: nil)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                if let toast = store.toast {
                    Text(toast).lineLimit(1)
                } else {
                    Text("\(store.systems.count) 个系统")
                    Text("·").foregroundStyle(.secondary.opacity(0.6))
                    Text("\(store.savedCount) 个已保存")
                }
                Spacer()
                Button("打开主窗口") {
                    openMainWindow()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.accent)

                Button("退出") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.system(size: 10))
                .foregroundStyle(Theme.detail)
            }
            .font(.system(size: 10))
            .foregroundStyle(Theme.detail)
            .padding(.horizontal, 11)
            .frame(height: 34)
            .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        }
        .frame(width: 410, height: 500)
        .background(Color.clear)
        .onAppear {
            store.menuBarSelectedID = nil
            searchFocused = true
        }
        .onDisappear {
            store.menuBarSelectedID = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notification in
            guard let window = notification.object as? NSWindow, window.level != .normal else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if !window.isVisible { store.menuBarSelectedID = nil }
            }
        }
        .task {
            while !Task.isCancelled {
                store.refreshMCPStatus()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .alert("删除系统？", isPresented: $store.showMenuDeleteSystemConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let selected = store.systems.first(where: { $0.id == store.menuBarSelectedID }) {
                    store.deleteSystem(selected)
                }
            }
        } message: {
            Text(store.deletionMessage(for: Set([store.menuBarSelectedID].compactMap { $0 })))
        }
    }

    private func handleRowClick(_ system: SAPSystem) {
        let now = Date()
        if store.lastMenuClickID == system.id,
           let last = store.lastMenuClickTime,
           now.timeIntervalSince(last) < NSEvent.doubleClickInterval {
            store.lastMenuClickID = nil
            store.lastMenuClickTime = nil
            store.menuBarSelectedID = system.id
            launchFromMenuBar(system)
        } else {
            store.menuBarSelectedID = system.id
            store.lastMenuClickID = system.id
            store.lastMenuClickTime = now
        }
    }

    private func launchFromMenuBar(_ system: SAPSystem) {
        guard store.hasPassword(for: system) else {
            store.showToast("请先在主窗口为 \(system.name) 设置密码")
            openMainWindow()
            return
        }
        store.performLaunch(system)
    }

    private func openMainWindow() {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            if let key = NSApp.keyWindow, key.level != .normal {
                key.close()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            store.resetMainSelection()
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

struct MenuBarDropDelegate: DropDelegate {
    let target: SAPSystem
    let store: SystemStore

    func dropEntered(info: DropInfo) {
        store.dropTargetSystemID = target.id
    }

    func dropExited(info: DropInfo) {
        if store.dropTargetSystemID == target.id {
            store.dropTargetSystemID = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else {
            store.draggingSystemID = nil
            store.dropTargetSystemID = nil
            return false
        }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String else { return }
            Task { @MainActor in
                store.moveSystem(id: id, before: target.id)
                store.draggingSystemID = nil
                store.dropTargetSystemID = nil
            }
        }
        return true
    }
}

struct MenuBarGroupDropDelegate: DropDelegate {
    let group: String
    let store: SystemStore

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let id = object as? String else { return }
            Task { @MainActor in
                store.moveSystemToGroup(id: id, group: group)
                store.draggingSystemID = nil
                store.dropTargetSystemID = nil
            }
        }
        return true
    }
}

struct MenuBarEditView: View {
    @EnvironmentObject var store: SystemStore
    let system: SAPSystem
    var onClose: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("修改系统")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    store.cancelMenuEdit()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.detail)
            }

            Text("\(system.sidClient) · \(system.server)")
                .font(.system(size: 10.5))
                .foregroundStyle(Theme.detail)

            TextField("显示名称", text: $store.menuEditName)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            HStack(spacing: 8) {
                Text("客户端")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                Spacer()
                TextField("默认", text: $store.menuEditClient)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 64)
            }

            HStack(spacing: 6) {
                Text("SAProuter")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                Spacer()
                TextField("主机（可留空）", text: $store.menuEditRouterHost)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5, design: .monospaced))
                TextField("3299", text: $store.menuEditRouterPort)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10.5, design: .monospaced))
                    .frame(width: 48)
            }

            TextField("SAP 用户", text: $store.menuEditUser)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            HStack(spacing: 8) {
                Text("登录语言")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                Spacer()
                TextField("EN", text: $store.menuEditLanguage)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 58)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("新密码（留空不修改）")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                SecureField("", text: $store.menuEditPassword)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

            if let error = store.menuEditError {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)

            HStack {
                Button("取消") {
                    store.cancelMenuEdit()
                    onClose()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Theme.detail)
                Spacer()
                ConnectionPreview(draft: store.editDraft(for: system, menu: true), original: system)
                Button("保存") {
                    store.saveMenuEdit()
                    if store.menuEditError == nil {
                        onClose()
                    }
                }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(16)
    }
}

struct MenuBarRow: View {
    @EnvironmentObject private var store: SystemStore
    let system: SAPSystem
    let selected: Bool

    var body: some View {
        HStack(spacing: 9) {
            SIDBadge(sid: system.sid, selected: selected, compact: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(system.name)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(system.name)
                    if system.displayOrigin != .sapGUI {
                        SourceMark(origin: system.displayOrigin)
                    }
                }
                Text("\(system.sidClient) · \(system.server) · \(system.displayUser) · \(system.lang)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.detail)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help("\(system.sidClient) · \(system.server) · \(system.displayUser) · \(system.lang)")
            }
            Spacer(minLength: 4)
            let state = store.mcpDisplayState(for: system)
            if state != .notSynced {
                MCPIndicator(state: state)
                    .help("\(state.title) · \(store.mcpDSHStatusText(for: system))")
            }
            KeyStatusIcon(saved: system.isPasswordSaved, size: 11)
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .background(RowSelection(selected: selected))
    }
}
