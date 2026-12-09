import SwiftUI

struct NewSystemView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss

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

            HStack(spacing: 12) {
                field("客户端", $store.newClient, placeholder: "800", width: 90)
                field("SAP 用户", $store.newUser, placeholder: "SAP_USER")
                field("登录语言", $store.newLanguage, placeholder: "EN", width: 70)
            }

            HStack(spacing: 12) {
                field("工作区", $store.newGroup, placeholder: "其他")
                field("SAProuter", $store.newRouterHost, placeholder: "可留空")
                field("端口", $store.newRouterPort, placeholder: "3299", width: 70)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("SAP 密码（可留空，稍后在管理密码里设置）")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                SecureField("", text: $store.newPassword)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
            }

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
}
