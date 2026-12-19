import SwiftUI

private final class MCPPreviewState: ObservableObject {
    @Published var isExpanded = false
}

struct MCPSyncView: View {
    @EnvironmentObject private var store: SystemStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var form: MCPForm
    @StateObject private var previewState = MCPPreviewState()

    private var urlIsValid: Bool { MCPConnection.validatedURL(form.url) != nil }
    private var clientIsValid: Bool {
        MCPConnection.validClient(form.client.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var validationError: String? {
        do {
            _ = try ConnectionResolver.resolveMCP(form.system, client: form.client)
            return nil
        } catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("同步到 DSH")
                    .font(.headline)
                Text("\(form.system.name) · \(form.system.displayUser) · \(form.system.lang)")
                    .foregroundStyle(.secondary)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ADT HTTPS 地址")
                        TextField("https://sap.example.com:44300", text: $form.url)
                            .accessibilityLabel("ADT HTTPS 地址")
                            .textFieldStyle(.roundedBorder)
                        if !form.url.isEmpty && !urlIsValid {
                            Text("请输入有效的 HTTPS 地址。")
                                .foregroundStyle(.red)
                        }
                    }

                    HStack {
                        Text("客户端")
                        TextField("三位编号", text: $form.client)
                            .accessibilityLabel("客户端")
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 90)
                            .disabled(!form.system.client.isEmpty)
                        if !form.client.isEmpty && !clientIsValid {
                            Text("请输入三位数字。")
                                .foregroundStyle(.red)
                        }
                    }

                    if let router = form.system.routerServer {
                        Text("RFC 经 SAProuter \(router)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }

            DisclosureGroup("MCP 配置预览", isExpanded: $previewState.isExpanded) {
                VStack(alignment: .leading, spacing: 7) {
                    DSHParameters(system: form.system, client: form.client, url: form.url)
                    Text(form.system.isPasswordSaved ? "使用已保存密码" : "尚未保存密码")
                }
                .padding(.top, 6)
            }
            .font(.system(size: 11))

            Text("DSH 使用此系统的已保存账号和密码，权限为只读。")
                .foregroundStyle(.secondary)
            if let error = validationError ?? form.error {
                Text(error).foregroundStyle(.red)
            } else if !store.mcpBridgeOnline {
                Text("DSH 同步插件上线后会读取此设置。")
                    .foregroundStyle(.secondary)
            } else if form.system.user.isEmpty {
                Text("请先为这个系统设置 SAP 用户。")
                    .foregroundStyle(.red)
            } else if !form.system.isPasswordSaved {
                Text("请到「管理密码」保存此系统的密码。")
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("同步到 DSH") {
                    do {
                        try store.saveMCP(for: form.system, url: form.url, client: form.client, forceNewRevision: true)
                        dismiss()
                    } catch {
                        form.error = error.localizedDescription
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!urlIsValid || validationError != nil)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}
