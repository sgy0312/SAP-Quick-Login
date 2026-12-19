import SwiftUI

struct PasswordPromptView: View {
    let system: SAPSystem
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("设置 \(system.name) 的密码")
                    .font(.system(size: 16, weight: .semibold))
                Text("客户端 \(system.clientLabel) · \(system.displayUser) · \(system.server) · \(system.lang)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            SecureField("SAP 密码", text: $store.passwordDraft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13))

            Text("密码只保存在本机加密密码库，不会写入 systems.json。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let error = store.passwordError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存并登录") {
                    do {
                        try store.savePassword(store.passwordDraft, for: system)
                        store.passwordPrompt = nil
                        store.passwordDraft = ""
                        store.passwordError = nil
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            store.performLaunch(system)
                        }
                    } catch {
                        store.passwordError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.passwordDraft.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

struct ManagePasswordsView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss

    private var selectedSystem: SAPSystem? {
        store.systems.first { $0.id == store.manageSelectionID }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("管理密码")
                        .font(.system(size: 16, weight: .semibold))
                    Text("密码保存在本机加密密码库，不会写入 systems.json。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(18)

            Divider()

            HStack(spacing: 0) {
                List(selection: $store.manageSelectionID) {
                    ForEach(store.systems) { system in
                        HStack(spacing: 9) {
                            SIDBadge(sid: system.sid, compact: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(system.name)
                                    .font(.system(size: 12, weight: .semibold))
                                Text("客户端 \(system.clientLabel) · \(system.displayUser) · \(system.server) · \(system.lang)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            KeyStatusIcon(saved: system.isPasswordSaved, size: 11)
                        }
                        .tag(system.id)
                    }
                }
                .listStyle(.sidebar)
                .frame(width: 320)

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    if let system = selectedSystem {
                        Text(system.name)
                            .font(.system(size: 14, weight: .semibold))
                        Text("客户端 \(system.clientLabel) · \(system.displayUser) · \(system.server) · \(system.lang)")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        TextField("显示名称", text: $store.manageName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))

                        HStack(spacing: 8) {
                            Text("客户端")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("默认", text: $store.manageClient)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 72)
                        }

                        HStack(spacing: 6) {
                            Text("SAProuter")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("主机（可留空）", text: $store.manageRouterHost)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            TextField("3299", text: $store.manageRouterPort)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 52)
                        }

                        TextField("SAP 用户", text: $store.manageUser)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))

                        HStack(spacing: 8) {
                            Text("登录语言")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Spacer()
                            TextField("EN", text: $store.manageLanguage)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(width: 58)
                        }

                        SecureField(system.isPasswordSaved ? "输入新密码以更新" : "输入 SAP 密码", text: $store.managePassword)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))

                        if let error = store.manageError {
                            Text(error)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.red)
                        }

                        HStack {
                            Button("保存修改") {
                                do {
                                    try store.updateSystemSettings(
                                        for: system,
                                        name: store.manageName,
                                        client: store.manageClient,
                                        routerHost: store.manageRouterHost,
                                        routerPort: store.manageRouterPort,
                                        user: store.manageUser,
                                        language: store.manageLanguage,
                                        password: store.managePassword
                                    )
                                    store.managePassword = ""
                                    store.manageError = nil
                                } catch {
                                    store.manageError = error.localizedDescription
                                }
                            }
                            .buttonStyle(.borderedProminent)

                            if system.isPasswordSaved {
                                Button("移除密码", role: .destructive) {
                                    store.manageError = nil
                                    store.deletePassword(for: system)
                                    store.managePassword = ""
                                }
                            }
                        }

                        HStack {
                            ConnectionPreview(draft: store.editDraft(for: system, menu: false), original: system)
                            Spacer()
                            Button("删除系统", role: .destructive) {
                                store.showDeleteSystemConfirm = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .padding(.top, 2)
                        }

                        Spacer()
                    } else {
                        Text("从左侧选择一个系统")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(20)
                .frame(width: 320, alignment: .leading)
            }

            Divider()

            HStack(spacing: 14) {
                Button("新增") {
                    store.beginNewSystem()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("从 SAP GUI 重新导入") {
                    store.requestImportFromLandscape()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(Theme.accent)
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(16)
        }
        .frame(width: 660, height: 520)
        .sheet(isPresented: $store.showNewSystem) {
            NewSystemView()
                .environmentObject(store)
        }
        .alert("删除系统？", isPresented: $store.showDeleteSystemConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let system = selectedSystem {
                    store.deleteSystem(system)
                }
            }
        } message: {
            Text(store.deletionMessage(for: Set([selectedSystem?.id].compactMap { $0 })))
        }
        .confirmationDialog(
            "重新导入 SAP GUI 系统？",
            isPresented: Binding(
                get: { store.pendingLandscapeImport != nil },
                set: { if !$0 { store.pendingLandscapeImport = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("取消", role: .cancel) { store.pendingLandscapeImport = nil }
            Button("确认导入") { store.confirmLandscapeImport() }
        } message: {
            Text(store.pendingLandscapeImport?.summary ?? "")
        }
        .onAppear {
            if store.manageSelectionID == nil {
                store.manageSelectionID = store.systems.first?.id
            }
            if let system = selectedSystem {
                store.manageName = system.name
                store.manageClient = system.client
                store.manageRouterHost = system.routerHost ?? ""
                store.manageRouterPort = system.routerPort ?? ""
                store.manageUser = system.user
                store.manageLanguage = system.lang
            }
            store.managePassword = ""
            store.manageError = nil
        }
        .onChange(of: store.manageSelectionID) { _, _ in
            if let system = selectedSystem {
                store.manageName = system.name
                store.manageClient = system.client
                store.manageRouterHost = system.routerHost ?? ""
                store.manageRouterPort = system.routerPort ?? ""
                store.manageUser = system.user
                store.manageLanguage = system.lang
            }
            store.managePassword = ""
            store.manageError = nil
        }
    }
}
