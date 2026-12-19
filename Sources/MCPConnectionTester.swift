import Darwin
import Foundation

struct MCPConnectionTestOutcome {
    let success: Bool
    let stage: String
    let message: String
    let durationMs: Int
}

enum MCPConnectionTester {
    static func run(
        connection: MCPConnection,
        system: SAPSystem,
        password: String,
        rfcLibrary: String?,
        nodeExecutable: String,
        serverPath: String,
        nodeModulePath: String,
        scriptPath: String,
        timeout: TimeInterval = 25
    ) -> MCPConnectionTestOutcome {
        let started = Date()
        // Only pass runtime essentials. Inherited SAP_SYSTEMS_FILE, SAP credentials,
        // MCP options and Node preload hooks must not override the selected target.
        let allowed = ["HOME", "PATH", "TMPDIR", "LANG", "LC_ALL", "NODE_EXTRA_CA_CERTS", "SSL_CERT_FILE", "SSL_CERT_DIR"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        do {
            guard connection.matches(system), !password.isEmpty, !password.utf8.contains(0) else {
                throw MCPSyncError.needsReview
            }
            for (key, value) in try connection.environment(rfcLibrary: rfcLibrary) {
                environment[key] = value
            }
        } catch {
            return MCPConnectionTestOutcome(
                success: false,
                stage: "配置检查",
                message: "请检查同步参数、凭据及所需运行库。",
                durationMs: elapsedMs(since: started)
            )
        }
        environment[connection.passwordVariable] = password
        environment["SAP_QL_NODE_EXECUTABLE"] = nodeExecutable
        environment["SAP_QL_MCP_SERVER"] = serverPath
        environment["NODE_PATH"] = nodeModulePath

        let process = Process()
        process.executableURL = URL(fileURLWithPath: nodeExecutable)
        process.arguments = [scriptPath]
        process.environment = environment
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return MCPConnectionTestOutcome(
                success: false,
                stage: "启动测试进程",
                message: "无法启动 Node 测试进程。",
                durationMs: elapsedMs(since: started)
            )
        }

        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while process.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            Thread.sleep(forTimeInterval: 0.3)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            return MCPConnectionTestOutcome(
                success: false,
                stage: "超时",
                message: "SAP 连接测试超过 \(Int(timeout)) 秒，已停止。",
                durationMs: elapsedMs(since: started)
            )
        }

        let data = output.fileHandleForReading.readDataToEndOfFile()
        return interpret(data, status: process.terminationStatus, started: started)
    }

    private struct Payload: Decodable {
        let ok: Bool
        let stage: String
    }

    private static func interpret(_ data: Data, status: Int32, started: Date) -> MCPConnectionTestOutcome {
        let messages = [
            "配置检查": "请检查测试程序路径。", "启动 MCP": "请检查 MCP 服务和依赖。",
            "初始化": "无法建立 MCP 会话。", "工具检查": "无法确认登录和注销工具可用。",
            "SAP 登录": "未收到登录成功确认，请检查网络和凭据。", "超时": "等待 MCP 响应超时。",
            "注销": "登录成功，注销未确认。", "关闭连接": "未能正常关闭测试连接。"
        ]
        let payload = try? JSONDecoder().decode(Payload.self, from: data)
        let success = payload?.ok == true && payload?.stage == "SAP 登录" && status == 0
        let stage = payload.flatMap { messages[$0.stage] == nil ? nil : $0.stage } ?? "测试进程"
        let message = success ? "SAP 连接验证通过" : (messages[stage] ?? "测试进程未返回有效结果。")
        return MCPConnectionTestOutcome(success: success, stage: stage, message: message, durationMs: elapsedMs(since: started))
    }

    private static func elapsedMs(since start: Date) -> Int {
        max(0, Int(Date().timeIntervalSince(start) * 1000))
    }
}
