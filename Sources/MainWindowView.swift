import SwiftUI
import AppKit

struct MainWindowView: View {
    @EnvironmentObject var store: SystemStore
    @ObservedObject private var vault = PasswordVault.shared
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            GlassShelfBackground(cornerRadius: 18)
            Color(nsColor: .windowBackgroundColor).opacity(0.74)

            VStack(spacing: 0) {
                Color(nsColor: .windowBackgroundColor).opacity(0.88)
                    .frame(height: 44)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)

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
                .stroke(Color.white.opacity(0.45), lineWidth: 1)
        )
        .frame(
            minWidth: store.layout == .compact ? 560 : 720,
            minHeight: store.layout == .compact ? 660 : 620
        )
        .background(Color.clear)
        .background(
            WindowAccessor { resolvedWindow in
                guard let resolvedWindow else { return }
                DispatchQueue.main.async {
                    configureWindow(resolvedWindow)
                    applyWindowSize(resolvedWindow)
                }
            }
        )
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                searchFocused = true
                if let window = NSApp.keyWindow {
                    configureWindow(window)
                    applyWindowSize(window)
                }
            }
        }
        .onChange(of: store.layout) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if let window = NSApp.keyWindow {
                    configureWindow(window)
                    applyWindowSize(window)
                }
            }
        }
        .sheet(isPresented: $store.showManagePasswords) {
            ManagePasswordsView()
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
    }

    private func configureWindow(_ window: NSWindow) {
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.titlebarAppearsTransparent = true
    }

    private func applyWindowSize(_ window: NSWindow) {
        let size = store.layout == .compact
            ? NSSize(width: 560, height: 660)
            : NSSize(width: 720, height: 620)
        let current = window.contentView?.bounds.size ?? .zero
        guard abs(current.width - size.width) > 1 || abs(current.height - size.height) > 1 else { return }
        window.setContentSize(size)
        window.center()
    }
}
