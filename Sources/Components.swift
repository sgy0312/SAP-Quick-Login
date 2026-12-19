import SwiftUI
import AppKit

struct SIDBadge: View {
    let sid: String
    var selected: Bool = false
    var compact: Bool = false

    var body: some View {
        Text(sid)
            .font(.system(size: compact ? 9 : 10, weight: .bold, design: .monospaced))
            .foregroundStyle(selected ? Theme.accent : Theme.detail)
            .frame(width: compact ? 32 : 34, height: compact ? 26 : 30)
            .background(
                RoundedRectangle(cornerRadius: compact ? 7 : 8)
                    .fill(selected ? Theme.selectedBadge : Theme.searchBackground)
            )
    }
}

struct SourceMark: View {
    let origin: SystemOrigin
    var body: some View {
        Text(origin == .manual ? "手动" : origin == .duplicate ? "副本" : origin.title)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(Theme.detail)
            .lineLimit(1)
            .layoutPriority(1)
            .help(origin.title)
            .accessibilityLabel(origin.title)
    }
}

extension MCPDisplayState {
    var tint: Color {
        switch self {
        case .verified: return Theme.green
        case .needsReview, .needsCredential, .unconfirmed: return Theme.amber
        case .failed, .testFailed: return Theme.error
        case .loaded, .syncing, .testing: return Theme.accent
        case .notSynced, .waitingForDSH: return Theme.detail
        }
    }

    var symbol: String {
        switch self {
        case .loaded: return "link"
        case .verified: return "checkmark.circle.fill"
        case .needsReview, .needsCredential, .unconfirmed: return "exclamationmark.triangle"
        case .failed, .testFailed: return "xmark.circle"
        case .waitingForDSH: return "clock"
        case .syncing, .testing: return "arrow.triangle.2.circlepath"
        case .notSynced: return "plus"
        }
    }
}

struct MCPIndicator: View {
    let state: MCPDisplayState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            if !reduceMotion && (state == .syncing || state == .testing) {
                ProgressView().controlSize(.mini).frame(width: 12, height: 12)
            } else {
                Image(systemName: state.symbol).frame(width: 12)
            }
            Text(state == .loaded ? "已加载" : state.title)
        }
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(state.tint)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("DSH MCP 同步状态")
        .accessibilityValue(state.title)
    }
}

struct KeyStatusIcon: View {
    let saved: Bool
    var size: CGFloat = 12

    var body: some View {
        Image(systemName: saved ? "key.fill" : "key.slash")
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(Theme.detail)
            .frame(width: 16)
            .accessibilityLabel(saved ? "已保存密码" : "未保存密码")
            .help(saved ? "已保存密码" : "未保存密码")
    }
}

struct LayoutSwitch: View {
    @Binding var layout: AppLayout

    var body: some View {
        HStack(spacing: 2) {
            ForEach(AppLayout.selectable) { item in
                Button {
                    layout = item
                } label: {
                    Image(systemName: item == .compact ? "list.bullet" : "sidebar.left")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 22, height: 22)
                        .foregroundStyle(layout == item ? Theme.accent : Theme.detail)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(layout == item ? Theme.window : Color.clear)
                                .shadow(color: layout == item ? .black.opacity(0.08) : .clear, radius: 1, y: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(item.title)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.searchBackground))
    }
}

struct SearchBar: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Theme.detail)

            TextField("搜索系统、SID、服务器…", text: $text, prompt: Text("搜索系统、SID、服务器…").foregroundColor(Theme.detail))
                .foregroundStyle(Theme.text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused(focused)
                .onSubmit(onSubmit)

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.detail)
                }
                .buttonStyle(.plain)
            }

            Text("⌘K")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.detail)
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Theme.window.opacity(0.7))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line, lineWidth: 1))
                )
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9).fill(Theme.searchBackground))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(focused.wrappedValue ? Theme.accent.opacity(0.75) : Color.clear, lineWidth: 1)
        )
    }
}

struct StatusBar: View {
    let count: Int
    let savedCount: Int
    let selectedCount: Int
    var onAdd: () -> Void
    var onEdit: () -> Void
    var onCopy: () -> Void
    var onDelete: () -> Void
    var onManage: () -> Void
    var onReimport: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            if selectedCount > 1 {
                Text("已选 \(selectedCount) 个系统")
            } else {
                Text("\(count) 个系统")
                Text("·").foregroundStyle(.secondary.opacity(0.6))
                Text("\(savedCount) 个已保存密码")
            }
            Spacer(minLength: 4)

            statusButton("新增", icon: "plus", action: onAdd)
            statusButton("修改", icon: "pencil", action: onEdit)
                .disabled(selectedCount == 0)
                .opacity(selectedCount == 0 ? 0.4 : 1)
            statusButton("复制系统", icon: "doc.on.doc", action: onCopy)
                .disabled(selectedCount == 0)
                .opacity(selectedCount == 0 ? 0.4 : 1)
            statusButton("删除", icon: "trash", action: onDelete, color: Theme.error)
                .disabled(selectedCount == 0)
                .opacity(selectedCount == 0 ? 0.4 : 1)
            statusButton("管理密码", icon: "key", action: onManage)
            statusButton("重新导入", icon: "arrow.clockwise", action: onReimport)
        }
        .font(.system(size: 10.5))
        .foregroundStyle(Theme.detail)
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Theme.window.opacity(0.18))
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private func statusButton(_ title: String, icon: String, action: @escaping () -> Void, color: Color = Theme.text) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
        .font(.system(size: 10.5))
        .foregroundStyle(color)
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }
}

struct TitleBar: View {
    @Binding var layout: AppLayout
    var onSettings: () -> Void

    var body: some View {
        ZStack {
            Text("SAP 快捷登录")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text)

            HStack(spacing: 4) {
                Spacer()
                LayoutSwitch(layout: $layout)
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.detail)
                .help("管理密码")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Theme.window.opacity(0.16))
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }
}

struct EmptyState: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.secondary.opacity(0.65))
                .padding(.bottom, 5)
            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.text)
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.detail)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 280)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}

struct ConnectionCopyActions: View {
    @EnvironmentObject private var store: SystemStore
    let system: SAPSystem

    var body: some View {
        Button("复制系统") {
            guard let current = store.systems.first(where: { $0.id == system.id }) else { return }
            store.duplicateSystem(current)
        }
        Divider()
        Button("复制连接信息") {
            guard let current = store.systems.first(where: { $0.id == system.id }) else { return }
            let copied = ConnectionClipboard.shared.copyConnection(current)
            store.showToast(copied ? "已复制连接信息" : "无法复制连接信息")
        }
        Button("复制密码") {
            guard let current = store.systems.first(where: { $0.id == system.id }),
                  let password = PasswordVault.shared.password(for: current) else {
                store.showToast("此条目没有可复制的密码")
                return
            }
            let copied = ConnectionClipboard.shared.copyPassword(password)
            store.showToast(copied ? "已复制密码，30 秒后清除" : "无法复制密码")
        }
        .disabled(!system.isPasswordSaved)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.black.opacity(0.86))
                    .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct WindowAccessor: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            onWindow(view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onWindow(nsView.window)
        }
    }
}
