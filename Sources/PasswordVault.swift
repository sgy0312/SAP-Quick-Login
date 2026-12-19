import Foundation
import CryptoKit
import CommonCrypto
import LocalAuthentication
import Security

enum VaultError: LocalizedError {
    case alreadyExists
    case notCreated
    case locked
    case wrongPassword
    case invalidFormat
    case cryptoFailure

    var errorDescription: String? {
        switch self {
        case .alreadyExists: return "加密密码库已经存在。"
        case .notCreated: return "还没有创建加密密码库。"
        case .locked: return "密码库已锁定，请先解锁。"
        case .wrongPassword: return "主密码不正确。"
        case .invalidFormat: return "密码库文件格式不正确或已损坏。"
        case .cryptoFailure: return "加密或解密失败。"
        }
    }
}

@MainActor
final class PasswordVault: ObservableObject {
    static let shared = PasswordVault()

    @Published private(set) var hasVault: Bool
    @Published private(set) var isUnlocked: Bool = false
    @Published var draftPassword = ""
    @Published var draftConfirm = ""
    @Published var message: String?

    private let vaultURL: URL
    private let iterations = 210_000
    private var salt = Data()
    private var key: SymmetricKey?
    private var payload = VaultPayload(passwords: [:])

    private struct VaultPayload: Codable {
        var passwords: [String: String]
    }

    private struct Envelope: Codable {
        var version: Int
        var kdf: String
        var iterations: Int
        var salt: String
        var nonce: String
        var ciphertext: String
        var tag: String
    }

    static func forMCP(at vaultURL: URL) -> PasswordVault {
        PasswordVault(vaultURL: vaultURL, interactive: false)
    }

    private init(vaultURL: URL? = nil, interactive: Bool = true) {
        if let vaultURL {
            self.vaultURL = vaultURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let directory = appSupport.appendingPathComponent("SAPQuickLogin", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            self.vaultURL = directory.appendingPathComponent("vault.json")
        }
        self.hasVault = FileManager.default.fileExists(atPath: self.vaultURL.path)
        if self.hasVault {
            tryAutoUnlock(interactive: interactive)
        }
    }

    private var masterService: String { "com.jt.sapquicklogin.vault" }
    private var masterAccount: String { "master" }

    private func saveMasterPasswordToKeychain(_ password: String) {
        guard let data = password.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: masterService,
            kSecAttrAccount as String: masterAccount
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        SecItemAdd(add as CFDictionary, nil)
    }

    private func loadMasterPasswordFromKeychain(interactive: Bool) -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: masterService,
            kSecAttrAccount as String: masterAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        if !interactive {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8) else { return nil }
        return password
    }

    private func tryAutoUnlock(interactive: Bool) {
        guard let password = loadMasterPasswordFromKeychain(interactive: interactive) else { return }
        try? unlock(password, saveMaster: false)
    }

    func createMasterPassword(_ password: String, confirm: String, saveMaster: Bool = true) throws {
        guard !hasVault else { throw VaultError.alreadyExists }
        guard password.count >= 8 else {
            throw NSError(domain: "SAPQuickLogin", code: 10, userInfo: [NSLocalizedDescriptionKey: "主密码至少 8 位。"])
        }
        guard password == confirm else {
            throw NSError(domain: "SAPQuickLogin", code: 11, userInfo: [NSLocalizedDescriptionKey: "两次输入的主密码不一致。"])
        }

        salt = randomSalt()
        key = try deriveKey(password: password, salt: salt, iterations: iterations)
        payload = VaultPayload(passwords: [:])
        try persist()
        hasVault = true
        isUnlocked = true
        if saveMaster { saveMasterPasswordToKeychain(password) }
        message = nil
        draftPassword = ""
        draftConfirm = ""
    }

    func unlock(_ password: String, saveMaster: Bool = true) throws {
        guard hasVault else { throw VaultError.notCreated }

        let data = try Data(contentsOf: vaultURL)
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard envelope.version == 1,
              envelope.kdf == "PBKDF2-HMAC-SHA256",
              let saltData = Data(base64Encoded: envelope.salt),
              let nonceData = Data(base64Encoded: envelope.nonce),
              let ciphertext = Data(base64Encoded: envelope.ciphertext),
              let tag = Data(base64Encoded: envelope.tag) else {
            throw VaultError.invalidFormat
        }

        let derived = try deriveKey(password: password, salt: saltData, iterations: envelope.iterations)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(box, using: derived)
        } catch {
            throw VaultError.wrongPassword
        }
        guard let decoded = try? JSONDecoder().decode(VaultPayload.self, from: plaintext) else {
            throw VaultError.invalidFormat
        }

        salt = saltData
        key = derived
        payload = decoded
        isUnlocked = true
        if saveMaster {
            saveMasterPasswordToKeychain(password)
        }
        message = nil
        draftPassword = ""
    }

    func lock() {
        key = nil
        payload = VaultPayload(passwords: [:])
        isUnlocked = false
    }

    func password(for system: SAPSystem) -> String? {
        guard isUnlocked else { return nil }
        return payload.passwords[system.credentialKey]
    }

    func hasPassword(for system: SAPSystem) -> Bool {
        guard isUnlocked else { return false }
        return payload.passwords[system.credentialKey] != nil
    }

    static func copiedPasswords(for copies: [(source: SAPSystem, copy: SAPSystem)], from passwords: [String: String]) -> [String: String] {
        var result = passwords
        for (source, copy) in copies {
            if let password = passwords[source.credentialKey] {
                result[copy.credentialKey] = password
            }
        }
        return result
    }

    func copyPasswords(for copies: [(source: SAPSystem, copy: SAPSystem)], perform: () throws -> Void) throws {
        guard isUnlocked else { throw VaultError.locked }
        try changePasswords({ $0 = Self.copiedPasswords(for: copies, from: $0) }, perform: perform)
    }

    func changePasswords(_ change: (inout [String: String]) -> Void, perform: () throws -> Void) throws {
        guard isUnlocked else { throw VaultError.locked }
        let previous = payload.passwords
        change(&payload.passwords)
        guard previous != payload.passwords else { return try perform() }
        do { try persist() } catch {
            payload.passwords = previous
            throw error
        }
        do { try perform() } catch {
            payload.passwords = previous
            do { try persist() } catch {
                throw NSError(domain: "SAPQuickLogin", code: 31, userInfo: [NSLocalizedDescriptionKey: "写入失败且密码库回滚失败，请停止修改并检查磁盘。"])
            }
            throw error
        }
    }

    var passwordCount: Int {
        isUnlocked ? payload.passwords.count : 0
    }

    private func persist() throws {
        guard let key else { throw VaultError.locked }
        let plaintext = try JSONEncoder().encode(payload)
        let nonce = AES.GCM.Nonce()
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
        let nonceData = sealed.nonce.withUnsafeBytes { Data($0) }
        let envelope = Envelope(
            version: 1,
            kdf: "PBKDF2-HMAC-SHA256",
            iterations: iterations,
            salt: salt.base64EncodedString(),
            nonce: nonceData.base64EncodedString(),
            ciphertext: sealed.ciphertext.base64EncodedString(),
            tag: sealed.tag.base64EncodedString()
        )
        let data = try JSONEncoder().encode(envelope)
        try data.write(to: vaultURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: vaultURL.path)
    }

    private func randomSalt() -> Data {
        var bytes = Data(count: 16)
        _ = bytes.withUnsafeMutableBytes { pointer in
            SecRandomCopyBytes(kSecRandomDefault, 16, pointer.baseAddress!)
        }
        return bytes
    }

    private func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        var derived = Data(count: 32)
        let passwordLength = password.utf8.count
        let saltLength = salt.count
        let status = derived.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                password.withCString { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes,
                        passwordLength,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        saltLength,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw VaultError.cryptoFailure }
        return SymmetricKey(data: derived)
    }
}
