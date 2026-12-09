import SwiftUI

struct VaultGateView: View {
    private enum Field {
        case master
        case confirm
    }

    @ObservedObject var vault: PasswordVault
    @ObservedObject var store: SystemStore
    let compact: Bool
    @FocusState private var focusedField: Field?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.accent)

            VStack(spacing: 5) {
                Text(vault.hasVault ? "解锁密码库" : "创建加密密码库")
                    .font(.system(size: compact ? 15 : 17, weight: .semibold))
                Text(vault.hasVault
                     ? "密码保存在本机加密文件里，需要主密码解锁。"
                     : "第一次使用请设置主密码。密码只保存在本机。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 8) {
                SecureField("主密码", text: $vault.draftPassword)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .focused($focusedField, equals: .master)
                    .onSubmit {
                        if vault.hasVault {
                            submit()
                        } else {
                            focusedField = .confirm
                        }
                    }

                if !vault.hasVault {
                    SecureField("再次输入主密码", text: $vault.draftConfirm)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 13))
                        .focused($focusedField, equals: .confirm)
                        .onSubmit { submit() }
                }
            }
            .frame(maxWidth: 300)

            if let message = vault.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button(vault.hasVault ? "解锁" : "创建密码库") {
                submit()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(vault.draftPassword.isEmpty)

            Text("首次解锁后会自动记住；换机或删除钥匙串后需要重新输入。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(26)
        .frame(width: compact ? 340 : 420)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                .shadow(color: .black.opacity(0.12), radius: 24, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Theme.line, lineWidth: 1)
        )
        .onAppear {
            vault.draftPassword = ""
            vault.draftConfirm = ""
            vault.message = nil
            focusedField = .master
        }
    }

    private func submit() {
        guard !vault.draftPassword.isEmpty else { return }
        do {
            if vault.hasVault {
                try vault.unlock(vault.draftPassword)
            } else {
                try vault.createMasterPassword(vault.draftPassword, confirm: vault.draftConfirm)
            }
            store.migrateKeychainIfNeeded()
            store.refreshPasswordFlags()
        } catch {
            vault.message = error.localizedDescription
        }
    }
}
