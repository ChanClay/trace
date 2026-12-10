import Foundation
import Security

enum LLMError: LocalizedError {
    case missingAPIKey
    case badURL
    case requestFailed(String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return "尚未配置 API Key，请在设置中填写。"
        case .badURL: return "接口地址无效。"
        case .requestFailed(let message): return "请求失败：\(message)"
        case .emptyResponse: return "接口未返回内容。"
        }
    }
}

enum Keychain {
    static let service = "com.clay.trace"
    private static let legacyService = "com.clay.aireport"

    static func read(_ account: String) -> String {
        read(account, service: service)
    }

    static func readLegacy(_ account: String) -> String {
        read(account, service: legacyService)
    }

    static func read(_ account: String, service: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    @discardableResult
    static func write(_ account: String, _ value: String) -> Bool {
        write(account, value, service: service)
    }

    @discardableResult
    static func write(_ account: String, _ value: String, service: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return true }
        var attributes = query
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
}

/// 密钥存储：系统钥匙串为主，另在本机留一份 0600 备份。
///
/// 钥匙串条目会校验写入者的代码签名，而 ad-hoc 签名每次编译都会变，
/// 升级后旧条目就属于「另一个应用」了。备份的作用是让升级后能自动把密钥
/// 重新写入钥匙串（绑定到新签名的 ACL），用户不必再手动重填。
enum SecretStore {
    private static let account = "llm-api-key"
    private static let fallbackKey = "aireport.llm-api-key"

    /// 备份文件：~/Library/Application Support/Trace/credentials.json（权限 0600）
    private static var backupURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("Trace", isDirectory: true)
            .appendingPathComponent("credentials.json")
    }

    static func read() -> String {
        let stored = Keychain.read(account)
        if !stored.isEmpty { return stored }

        // 钥匙串读不到：多半是换了签名，用本机备份恢复并重新绑定钥匙串 ACL
        if let backup = readBackup(), !backup.isEmpty {
            Keychain.write(account, backup)
            return backup
        }

        // 旧版本密钥迁移
        let legacy = Keychain.readLegacy(account)
        if !legacy.isEmpty {
            write(legacy)
            return legacy
        }

        // 更早版本写进偏好设置的兜底值
        let fallback = UserDefaults.standard.string(forKey: fallbackKey) ?? ""
        if !fallback.isEmpty {
            write(fallback)
        }
        return fallback
    }

    static func write(_ value: String) {
        // 钥匙串可能因签名变化失败，此时备份仍会写下去，下次启动能自动恢复
        Keychain.write(account, value)
        writeBackup(value)
        UserDefaults.standard.removeObject(forKey: fallbackKey)
    }

    // MARK: - 本机备份

    private static func readBackup() -> String? {
        guard let data = try? Data(contentsOf: backupURL),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any],
              let value = dictionary[account] as? String else { return nil }
        return value
    }

    private static func writeBackup(_ value: String) {
        let fileManager = FileManager.default
        let url = backupURL
        guard !value.isEmpty else {
            try? fileManager.removeItem(at: url)
            return
        }
        try? fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        guard let data = try? JSONSerialization.data(
            withJSONObject: [account: value],
            options: [.prettyPrinted]
        ) else { return }
        try? data.write(to: url, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

struct LLMClient {
    struct Message: Codable {
        let role: String
        let content: String
    }

    struct RequestBody: Codable {
        let model: String
        let messages: [Message]
        let temperature: Double
        let stream: Bool
    }

    struct ResponseBody: Codable {
        struct Choice: Codable {
            struct Msg: Codable {
                let content: String
            }
            let message: Msg
        }
        let choices: [Choice]
    }
}

extension LLMClient {
    /// 连通性测试：发一条极短请求，返回模型回复
    static func testConnection(settings: AppSettings, apiKey: String) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LLMError.missingAPIKey }

        var base = settings.llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badURL }

        let body = RequestBody(
            model: settings.llmModel,
            messages: [Message(role: "user", content: "只回复两个字：连通")],
            temperature: 0,
            stream: false
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 30
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LLMError.requestFailed(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.requestFailed("HTTP \(http.statusCode) " + String(detail.prefix(200)))
        }
        guard let decoded = try? JSONDecoder().decode(ResponseBody.self, from: data),
              let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) else {
            throw LLMError.emptyResponse
        }
        return content
    }
}

extension LLMClient {
    static func generateMonthlySummary(digest: [String],
                                       settings: AppSettings,
                                       apiKey: String) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LLMError.missingAPIKey }

        var base = settings.llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/chat/completions") else { throw LLMError.badURL }

        let systemPrompt = "你是一名资深技术负责人，需要根据给定的月度工作记录，撰写一段中文月度工作总结。\n"
            + "要求：\n"
            + "1. 只输出一个自然段，不要标题、不要列表、不要换行、不要解释；\n"
            + "2. 先用一句话总述本月围绕哪几条工作线展开，再按工作线分段陈述，保留其中的数字与量化信息；\n"
            + "3. 语气客观、书面化，适度使用新增、优化、修复、搭建、打通等动词；\n"
            + "4. 结尾一句话说明为后续工作打下基础或下一步方向；\n"
            + "5. 篇幅约 " + String(settings.llmMonthlyLength) + " 字，不要编造记录中没有的信息。"

        let digestText = digest.isEmpty ? "（无记录）" : digest.joined(separator: "\n")
        let userPrompt = "风格示例：\n" + ReportBuilder.monthStyleSample + "\n\n"
            + "本月工作记录：\n" + digestText + "\n\n请输出月度总结："

        let body = RequestBody(
            model: settings.llmModel,
            messages: [
                Message(role: "system", content: systemPrompt),
                Message(role: "user", content: userPrompt)
            ],
            temperature: settings.llmTemperature,
            stream: false
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 90
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw LLMError.requestFailed(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            let detail = String(data: data, encoding: .utf8) ?? ""
            throw LLMError.requestFailed("HTTP \(http.statusCode) " + String(detail.prefix(300)))
        }

        guard let decoded = try? JSONDecoder().decode(ResponseBody.self, from: data),
              let content = decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw LLMError.emptyResponse
        }
        return content
    }
}
