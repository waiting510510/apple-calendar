import Foundation

struct Provider: Identifiable {
    let id: String
    let title: String
    let base: String
    struct Group: Identifiable {
        let id: String
        let items: [Provider]
    }

    init(_ id: String, _ title: String, _ base: String) {
        self.id = id
        self.title = title
        self.base = base
    }

    static let groups: [Group] = [
        Group(id: "国内服务", items: [
            .init("deepseek", "DeepSeek", "https://api.deepseek.com"),
            .init("kimi", "Kimi · 月之暗面", "https://api.moonshot.cn/v1"),
            .init("minimax", "MiniMax", "https://api.minimaxi.com/v1"),
            .init("qwen", "通义千问 · 阿里云百炼", "https://dashscope.aliyuncs.com/compatible-mode/v1"),
            .init("doubao", "豆包 · 火山方舟", "https://ark.cn-beijing.volces.com/api/v3"),
            .init("glm", "智谱 GLM", "https://open.bigmodel.cn/api/paas/v4"),
            .init("hunyuan", "腾讯混元", "https://api.hunyuan.cloud.tencent.com/v1"),
            .init("baidu", "文心 · 百度千帆", "https://qianfan.baidubce.com/v2"),
        ]),
        Group(id: "国际服务", items: [
            .init("openai", "OpenAI", "https://api.openai.com/v1"),
            .init("claude", "Claude · Anthropic", "https://api.anthropic.com/v1"),
            .init("gemini", "Gemini · Google", "https://generativelanguage.googleapis.com/v1beta/openai"),
            .init("grok", "Grok · xAI", "https://api.x.ai/v1"),
            .init("cohere", "Cohere", "https://api.cohere.ai/compatibility/v1"),
            .init("mistral", "Mistral", "https://api.mistral.ai/v1"),
            .init("moonshot", "Kimi · 国际", "https://api.moonshot.ai/v1"),
            .init("international", "通义千问 · 国际", "https://dashscope-intl.aliyuncs.com/compatible-mode/v1"),
            .init("zai", "Z.ai", "https://api.z.ai/api/paas/v4"),
        ]),
        Group(id: "聚合与推理平台", items: [
            .init("silicon", "硅基流动", "https://api.siliconflow.cn/v1"),
            .init("fireworks", "Fireworks AI", "https://api.fireworks.ai/inference/v1"),
            .init("groq", "Groq", "https://api.groq.com/openai/v1"),
            .init("nvidia", "NVIDIA NIM", "https://integrate.api.nvidia.com/v1"),
            .init("openrouter", "OpenRouter", "https://openrouter.ai/api/v1"),
        ]),
        Group(id: "本机模型", items: [
            .init("lmstudio", "LM Studio", "http://localhost:1234/v1"),
            .init("ollama", "Ollama", "http://localhost:11434/v1"),
        ]),
    ]
    static let custom = Provider("custom", "自定义接口", "")
    static let catalog = groups.flatMap(\.items) + [custom]

    func configuredModel(_ stored: String?, endpoint: String) -> String {
        if id == "deepseek", endpoint == base, stored == nil || ["deepseek-chat","deepseek-v4-flash","deepseek-v4-flash-vision-exp","ds-flash"].contains(stored ?? "") {
            return "deepseek-flash"
        }
        return stored ?? ""
    }

    static func find(_ id: String) -> Provider {
        catalog.first { $0.id == id } ?? catalog.last!
    }

    static func local(_ endpoint: String) -> Bool {
        ["localhost","127.0.0.1"].contains(URL(string: endpoint)?.host ?? "")
    }

    static func cleanKey(_ raw: String) -> String {
        let spaces = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200B}\u{FEFF}"))
        let value = raw.trimmingCharacters(in: spaces)
        if value.lowercased().hasPrefix("bearer ") {
            return String(value.dropFirst(7)).trimmingCharacters(in: spaces)
        }
        return value
    }

    static func request(_ endpoint: String, _ path: String, _ key: String) throws -> URLRequest {
        let base = endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + "/" + path), url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && local(base)) else {
            throw NSError(domain: "tocal", code: 4, userInfo: [NSLocalizedDescriptionKey: "请检查接口地址"])
        }
        let key = cleanKey(key)
        guard key.lowercased() != "bearer", !key.contains(where: { $0.isWhitespace || $0.isNewline }) else {
            throw NSError(domain:"tocal",code:5,userInfo:[NSLocalizedDescriptionKey:"密钥格式不正确，请重新复制 API Key"])
        }
        guard !key.isEmpty || local(base) else {
            throw NSError(domain: "tocal", code: 5, userInfo: [NSLocalizedDescriptionKey: "请先填写 API Key"])
        }
        var req = URLRequest(url: url)
        if !key.isEmpty { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        return req
    }

    static func available(_ endpoint: String, _ key: String) async throws -> [String] {
        var req = try request(endpoint,"models",key)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let root = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              let rows = root["data"] as? [[String:Any]] else { throw URLError(.badServerResponse) }
        let ids = chatModels(rows, openAI: req.url?.host == "api.openai.com")
        guard !ids.isEmpty else { throw URLError(.cannotParseResponse) }
        return ids
    }

    static func chatModels(_ rows: [[String:Any]], openAI: Bool = false) -> [String] {
        let excluded = #"(^|[/_.:-])(healthcare|live|codex|search|instruct|research|computer-use|deprecated|legacy|retired|obsolete|offline|discontinued|preview|experimental|beta|alpha|embedding[s]?|embed|rerank(er)?|tts|whisper|audio|realtime|transcribe|moderation|image|video|dall-e|sora|babbage|davinci|gpt-3([.]5)?|deepseek-chat|deepseek-reasoner|deepseek-v4-flash)([/_.:-]|$)"#
        var seen = Set<String>()
        let ordered = rows.sorted { ($0["created"] as? Int ?? 0) > ($1["created"] as? Int ?? 0) }
        let filtered = ordered.compactMap { row -> String? in
            guard let id = row["id"] as? String, !id.isEmpty,
                  row["deprecated"] as? Bool != true,
                  row["active"] as? Bool != false,
                  row["available"] as? Bool != false else { return nil }
            let status = (row["status"] as? String ?? "").lowercased()
            guard !["disabled","unavailable","deactivated","deleted","archived","sunset"].contains(status),
                  (id.lowercased() + "/" + status).range(of: excluded, options: .regularExpression) == nil,
                  id.range(of: #"-20[0-9]{2}-[0-9]{2}-[0-9]{2}$"#, options:.regularExpression) == nil else { return nil }
            if let arch = row["architecture"] as? [String:Any],
               let outputs = arch["output_modalities"] as? [String], !outputs.contains("text") { return nil }
            if let methods = row["supported_endpoints"] as? [String],
               !methods.contains(where: { $0.contains("chat/completions") || $0 == "chat" }) { return nil }
            return seen.insert(id.lowercased()).inserted ? id : nil
        }
        guard openAI else { return filtered }
        // Keep the newest generation and only one version per general-purpose family.
        var families = Set<String>()
        var major: String?
        return filtered.sorted { $0.localizedStandardCompare($1) == .orderedDescending }.filter { id in
            let parts = id.split(separator: "-")
            guard parts.count >= 2, parts[0] == "gpt",
                  let version = parts[1].split(separator: ".").first, Int(version) != nil else { return false }
            if major == nil { major = String(version) }
            guard String(version) == major else { return false }
            let family = parts.dropFirst(2).joined(separator: "-")
            return families.insert(family).inserted
        }
    }
}
