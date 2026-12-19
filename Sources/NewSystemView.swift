import SwiftUI

struct NewSystemView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss
    private var draft: ConnectionDraft {
        var value = ConnectionDraft()
        value.name = store.newName
        value.sid = store.newSid
        value.host = store.newHost
        value.port = store.newPort
        value.client = store.newClient
        value.user = store.newUser
        value.language = store.newLanguage
        value.systemName = store.newSid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        value.routerHost = store.newRouterHost
        value.routerPort = store.newRouterPort
        return value
    }

    private var portError: String? {
        guard !store.newPort.isEmpty, (try? ConnectionResolver.normalizedPort(store.newPort)) == nil else { return nil }
        return "端口需为 1–65535 的数字。"
    }

    private var clientError: String? {
        guard !store.newClient.isEmpty,
              (try? ConnectionResolver.normalizedClient(store.newClient, allowEmpty: true)) == nil else { return nil }
        return "客户端需为三位数字，或留空。"
    }

    private var languageError: String? {
        guard !store.newLanguage.isEmpty,
              (try? ConnectionResolver.normalizedLanguage(store.newLanguage)) == nil else { return nil }
        return "登录语言需为两位字母。"
    }

    private var routerPortError: String? {
        do {
            _ = try ConnectionResolver.normalizedRouter(host: store.newRouterHost, port: store.newRouterPort)
            return nil
        } catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("新增系统")
                        .font(.system(size: 16, weight: .semibold))
                    Text("手动添加一个 SAP GUI 连接")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.showNewSystem = false
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 12) {
                field("显示名称", $store.newName, placeholder: "例如 生产系统")
                field("SID", $store.newSid, placeholder: "例如 PRD", width: 90)
            }

            HStack(spacing: 12) {
                field("服务器地址", $store.newHost, placeholder: "10.0.0.10")
                field("端口", $store.newPort, placeholder: "3200", width: 80)
            }
            if let portError {
                validationLabel(portError)
            }

            HStack(spacing: 12) {
                field("客户端", $store.newClient, placeholder: "800", width: 90)
                field("SAP 用户", $store.newUser, placeholder: "SAP_USER")
                field("登录语言", $store.newLanguage, placeholder: "EN", width: 70)
            }
            if let clientError { validationLabel(clientError) }
            if let languageError { validationLabel(languageError) }

            HStack(spacing: 12) {
                field("工作区", $store.newGroup, placeholder: "其他")
                field("SAProuter", $store.newRouterHost, placeholder: "可留空")
                field("端口", $store.newRouterPort, placeholder: "3299", width: 70)
            }
            if let routerPortError { validationLabel(routerPortError) }

            VStack(alignment: .leading, spacing: 4) {
                Text("SAP 密码（可留空，稍后在管理密码里设置）")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                SecureField("", text: $store.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

            ConnectionPreview(draft: draft)

            if let error = store.newError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("取消") {
                    store.showNewSystem = false
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Button("保存") {
                    do {
                        try store.addSystemFromForm()
                        store.showNewSystem = false
                        dismiss()
                    } catch {
                        store.newError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.newName.isEmpty || store.newSid.isEmpty || store.newHost.isEmpty || store.newPort.isEmpty)
            }
            .padding(.top, 2)
        }
        .padding(22)
        .frame(width: 560)
    }

    private func field(_ title: String, _ text: Binding<String>, placeholder: String, width: CGFloat? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
                .frame(width: width)
        }
        .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    private func validationLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(.red)
            .fixedSize(horizontal: false, vertical: true)
    }
}
