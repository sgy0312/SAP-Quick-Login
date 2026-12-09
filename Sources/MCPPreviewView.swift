import SwiftUI
import AppKit

struct MCPPreviewView: View {
    @EnvironmentObject var store: SystemStore
    @Environment(\.dismiss) private var dismiss
    let system: SAPSystem

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("生成 DSH MCP 配置")
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(system.name) · \(system.sid)/\(system.clientLabel) · \(system.server)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.showMCPPreview = false
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            if let generated = store.mcpGenerated {
                Text("系统文件：\(generated.systemsFileURL.path)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("systems 配置")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(generated.systemsJSON)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        Text("写入 profile 的片段")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(generated.yamlSnippet)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background(Color(nsColor: .textBackgroundColor).opacity(0.55))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                .frame(maxHeight: 430)

                Text("密码不写入配置文件，使用 ${env:SAP_QL_PASSWORD}；启动 DSH 前需要设置该环境变量。当前只生成配置文件，不直接修改 profile。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("复制 JSON") {
                        copy(generated.systemsJSON)
                    }
                    Button("复制 YAML") {
                        copy(generated.yamlSnippet)
                    }
                    Button("保存配置文件") {
                        do {
                            try save(generated)
                            store.showToast("MCP 配置已保存")
                        } catch {
                            store.errorMessage = error.localizedDescription
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Spacer()
                    Button("关闭") {
                        store.showMCPPreview = false
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            } else {
                Text(store.mcpError ?? "没有生成配置。")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                Spacer()
                HStack {
                    Spacer()
                    Button("关闭") {
                        store.showMCPPreview = false
                        dismiss()
                    }
                }
            }
        }
        .padding(22)
        .frame(width: 760, height: 620)
    }

    private func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func save(_ generated: GeneratedMCPConfig) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: generated.systemsFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: generated.yamlFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try generated.systemsJSON.write(to: generated.systemsFileURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: generated.systemsFileURL.path)
        try generated.yamlSnippet.write(to: generated.yamlFileURL, atomically: true, encoding: .utf8)
    }
}
