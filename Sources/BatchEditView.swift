import SwiftUI

struct BatchEditView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("批量修改")
                        .font(.system(size: 16, weight: .semibold))
                    Text("已选 \(store.selectionCount) 个系统；留空表示不修改该项")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.showBatchEdit = false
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
                field("工作区", $store.batchGroup, placeholder: "不修改")
                field("客户端", $store.batchClient, placeholder: "不修改", width: 90)
                field("登录语言", $store.batchLanguage, placeholder: "不修改", width: 80)
            }

            HStack(spacing: 12) {
                field("SAProuter 主机", $store.batchRouterHost, placeholder: "不修改")
                field("端口", $store.batchRouterPort, placeholder: "3299", width: 80)
            }

            if let error = store.batchError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("取消") {
                    store.showBatchEdit = false
                    dismiss()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                Button("应用到 \(store.selectionCount) 个系统") {
                    store.applyBatchEdit()
                    if store.batchError == nil {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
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
