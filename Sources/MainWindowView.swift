import SwiftUI
import AppKit

struct MainWindowView: View {
    @EnvironmentObject var store: SystemStore
    @ObservedObject private var vault = PasswordVault.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            GlassShelfBackground(cornerRadius: 18)
            Theme.window.opacity(ShelfGlass.reduceTransparency ? 1 : 0.92)

            Group {
                if vault.isUnlocked {
                VStack(spacing: 0) {
                    TitleBar(layout: $store.layout) {
                        store.showManagePasswords = true
                    }

                    if store.layout == .compact {
                        CompactView(searchFocused: $searchFocused, onManage: { store.showManagePasswords = true })
                    } else {
                        SplitView(searchFocused: $searchFocused, onManage: { store.showManagePasswords = true })
                    }
                }
            } else {
                    VaultGateView(vault: vault, store: store, compact: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .frame(minWidth: 600, minHeight: 480)
        // Cover the native title bar outside the rounded content clip, leaving the list glass intact.
        .background(alignment: .top) {
            Theme.window
                .frame(height: 44)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .background(
            WindowAccessor { resolvedWindow in
                guard let resolvedWindow else { return }
                DispatchQueue.main.async {
                    configureWindow(resolvedWindow)
                }
            }
        )
        .onAppear {
            store.resetMainSelection()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                searchFocused = true
                if let window = NSApp.keyWindow {
                    configureWindow(window)
                }
            }
        }
        .onDisappear {
            store.resetMainSelection()
        }
        .onChange(of: store.layout) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if let window = NSApp.keyWindow {
                    configureWindow(window)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                store.refreshMCPStatus()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .sheet(isPresented: $store.showManagePasswords) {
            ManagePasswordsView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showNewSystem) {
            NewSystemView()
                .environmentObject(store)
        }
        .sheet(isPresented: $store.showBatchEdit) {
            BatchEditView()
                .environmentObject(store)
        }
        .sheet(item: $store.mcpForm) { form in
            MCPSyncView(form: form)
                .environmentObject(store)
        }
        .sheet(item: $store.passwordPrompt) { system in
            PasswordPromptView(system: system)
                .environmentObject(store)
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                ToastView(text: toast)
                    .padding(.bottom, 54)
            }
        }
        .alert("删除选中的系统？", isPresented: $store.showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                store.deleteSelectedSystems()
            }
        } message: {
            Text(store.deletionMessage(for: store.selectedSystemIDs))
        }
        .confirmationDialog(
            "重新导入 SAP GUI 系统？",
            isPresented: Binding(
                get: { !store.showManagePasswords && store.pendingLandscapeImport != nil },
                set: { if !$0 { store.pendingLandscapeImport = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("取消", role: .cancel) { store.pendingLandscapeImport = nil }
            Button("确认导入") { store.confirmLandscapeImport() }
        } message: {
            Text(store.pendingLandscapeImport?.summary ?? "")
        }
        .alert(
            "出错了",
            isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .modifier(WindowKeyNavigation(
            isActive: vault.isUnlocked,
            onFocusSearch: { searchFocused = true },
            onMove: { store.moveMainSelection(by: $0) },
            onReturn: {
                guard let selected = store.selectedSystem else { return false }
                store.requestLaunch(selected)
                return true
            },
            onEscape: {
                if !store.searchText.isEmpty {
                    store.searchText = ""
                    return true
                }
                if store.selectedSystem != nil {
                    store.resetMainSelection()
                    return true
                }
                return false
            }
        ))
    }

    private func configureWindow(_ window: NSWindow) {
        window.styleMask.insert(.resizable)
        window.contentMinSize = NSSize(width: 600, height: 480)
        window.setFrameAutosaveName("SAPQuickLoginMain")
        window.isOpaque = false
        window.backgroundColor = NSColor(Theme.window)
        window.hasShadow = true
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = false
    }
}
