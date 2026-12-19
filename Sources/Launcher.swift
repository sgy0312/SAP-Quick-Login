import Foundation

enum LaunchError: LocalizedError {
    case missingUser
    case unsupportedAmpersand
    case tempWriteFailed(String)
    case openFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingUser:
            return "这个系统没有配置 SAP 用户，无法登录。"
        case .unsupportedAmpersand:
            return "密码中包含 &，.sapc 连接串无法正确解析。请改用加密密码库 + 键盘输入方案。"
        case .tempWriteFailed(let message):
            return "无法生成临时连接文件：\(message)"
        case .openFailed(let message):
            return "无法打开 SAP GUI for Java：\(message)"
        }
    }
}

struct Launcher {
    static func connectionString(for system: SAPSystem, password: String) throws -> String {
        let resolved = try ConnectionResolver.resolve(
            ConnectionDraft(system: system),
            purpose: .launch,
            allowEmptyUser: false
        )
        return ConnectionResolver.launchConnectionString(resolved, password: password)
    }

    static func launch(system: SAPSystem, password: String) throws {
        guard !system.user.isEmpty else { throw LaunchError.missingUser }
        guard !password.contains("&") else { throw LaunchError.unsupportedAmpersand }

        let connection = try connectionString(for: system, password: password)
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sapquicklogin-\(UUID().uuidString).sapc")

        do {
            try connection.write(to: fileURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            throw LaunchError.tempWriteFailed(error.localizedDescription)
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-b", "com.sap.platin", fileURL.path]

        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            throw LaunchError.openFailed(error.localizedDescription)
        }

        guard process.terminationStatus == 0 else {
            throw LaunchError.openFailed("未找到 SAP GUI for Java，或系统拒绝打开连接文件。")
        }

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 20) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
