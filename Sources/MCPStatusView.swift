import SwiftUI

struct MCPStatusView: View {
    @EnvironmentObject private var store: SystemStore
    let system: SAPSystem
    @Environment(\.dismiss) private var dismiss

    private var key: String { MCPConnection.key(for: system.id) }

    var body: some View {
        let state = store.mcpDisplayState(for: system)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("DSH MCP")
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(state.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(state.tint)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(state.tint.opacity(0.10))
                    )
            }

            Text("\(system.name) · \(system.displayUser) · \(system.sidClient)")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)

            Divider()

            infoRow("DSH 状态", store.mcpDSHStatusText(for: system))
            infoRow("SAP 测试", testSummary)

            if !store.mcpBridgeOnline {
                Text("DSH 同步插件未上线。已确认配置的系统仍可单独测试。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Divider()

            if store.mcpTestingKeys.contains(key) {
                HStack(spacing: 7) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在测试 SAP 连接…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button("测试 SAP 连接") {
                    store.testSAPConnection(for: system)
                }
                .disabled(store.mcpConnections[key]?.matches(system) != true || !system.isPasswordSaved)
            }

            Button("重新同步") {
                store.resyncMCP(for: system)
                dismiss()
            }
            .disabled(store.mcpConnections[key] == nil)

            Button("连接设置") {
                store.syncMCP(for: system, review: true)
                dismiss()
            }

            if store.mcpConnections[key] != nil {
                Button("取消同步", role: .destructive) {
                    store.disconnectMCP(for: system)
                    dismiss()
                }
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear { store.refreshMCPStatus() }
    }

    private var testSummary: String {
        if store.mcpTestingKeys.contains(key) { return "测试中" }
        guard let result = store.mcpTestResult(for: system) else { return "尚未测试" }
        let time = result.testedAt.formatted(date: .abbreviated, time: .shortened)
        return result.success ? "验证通过 · \(time)" : "\(result.stage)：\(result.message) · \(time)"
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            Text(value)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 10.5))
    }

}
