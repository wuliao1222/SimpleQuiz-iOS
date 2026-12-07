import Foundation

/// 简答题 AI 判分服务（支持 OpenAI 兼容 / DeepSeek / 通义千问 / 智谱 / Kimi / 豆包 / Google Gemini / Anthropic Claude / 自定义接口）
enum AIGradingService {
    enum ServiceError: LocalizedError {
        case missingAPIKey
        case invalidEndpointURL
        case httpError(Int, String)
        case emptyResponse
        case parseFailed(String)

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "尚未填写 API Key，请前往「设置 -> AI 批改配置」填写"
            case .invalidEndpointURL:
                return "API 接口地址格式无效，请检查 Base URL"
            case .httpError(let code, let detail):
                return "API 请求失败 (HTTP \(code))：\(detail)"
            case .emptyResponse:
                return "AI 未返回有效内容"
            case .parseFailed(let raw):
                let snippet = String(raw.prefix(120))
                return "无法解析 AI 评分结果：\(snippet)"
            }
        }
    }

    /// 批改单道简答题
    static func gradeShortAnswer(
        question: Question,
        userAnswer: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> AIGradeResult {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw ServiceError.missingAPIKey
        }

        let trimmedUserAnswer = userAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedUserAnswer.isEmpty {
            return AIGradeResult(score: 0, feedback: "未作答。")
        }

        let systemPrompt = buildSystemPrompt(config: config)
        let userPrompt = buildUserPrompt(question: question, userAnswer: trimmedUserAnswer)

        let rawContent = try await sendChatCompletion(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            config: config,
            apiKey: trimmedKey
        )

        return try parseGradeResult(from: rawContent, maxScore: question.score)
    }

    /// 测试 API 连接与密钥有效性
    static func testConnection(config: AIConfig, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw ServiceError.missingAPIKey
        }

        let start = Date()
        let reply = try await sendChatCompletion(
            systemPrompt: "你是连接测试助手，请仅回复 OK。",
            userPrompt: "请回复 OK",
            config: config,
            apiKey: trimmedKey
        )
        let elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
        let preview = reply.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)
        return "连接成功（耗时 \(elapsedMs) ms，返回：\(preview)）"
    }

    // MARK: - Prompt 构造

    private static func buildSystemPrompt(config: AIConfig) -> String {
        var lines = [
            "你是一位严谨、客观的阅卷老师，负责批改考生的简答题。",
            config.strictness.promptInstruction,
            "你必须严格按照以下 JSON 格式返回结果，不要输出任何额外解释或代码块标记：",
            "{\"score\": <0到满分之间的数字，可保留1位小数>, \"feedback\": \"<80字以内的中文评语，简明指出答对要点与欠缺要点>\"}"
        ]
        let extra = config.customGradingPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extra.isEmpty {
            lines.append("用户补充要求：\(extra)")
        }
        return lines.joined(separator: "\n")
    }

    private static func buildUserPrompt(question: Question, userAnswer: String) -> String {
        var sections = [
            "【题目】\n\(question.stem)",
            "【满分分值】\n\(question.formattedScore) 分",
            "【参考答案】\n\(question.answer)"
        ]
        if let exp = question.explanation, !exp.isEmpty {
            sections.append("【题目解析】\n\(exp)")
        }
        sections.append("【考生作答】\n\(userAnswer)")
        sections.append("请按满分 \(question.formattedScore) 分打分并仅返回合法 JSON。")
        return sections.joined(separator: "\n\n")
    }

    // MARK: - 多协议 HTTP 请求分发

    private static func sendChatCompletion(
        systemPrompt: String,
        userPrompt: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> String {
        switch config.effectiveProtocol {
        case .openAICompatible:
            return try await callOpenAICompatible(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                config: config,
                apiKey: apiKey
            )
        case .anthropic:
            return try await callAnthropic(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                config: config,
                apiKey: apiKey
            )
        case .gemini:
            return try await callGemini(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt,
                config: config,
                apiKey: apiKey
            )
        }
    }

    /// 1. OpenAI 兼容协议（OpenAI / DeepSeek / 通义千问 / 智谱 / Kimi / 豆包 / 硅基流动 / OpenRouter / 自定义）
    private static func callOpenAICompatible(
        systemPrompt: String,
        userPrompt: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> String {
        let url = try resolveOpenAIEndpoint(config.baseURL)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "model": model.isEmpty ? config.provider.defaultModel : model,
            "temperature": 0.1,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw ServiceError.emptyResponse
        }

        if let text = message["content"] as? String, !text.isEmpty {
            return text
        }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if !joined.isEmpty { return joined }
        }
        throw ServiceError.emptyResponse
    }

    /// 2. Anthropic Claude Messages 协议
    private static func callAnthropic(
        systemPrompt: String,
        userPrompt: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> String {
        let url = try resolveAnthropicEndpoint(config.baseURL)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let body: [String: Any] = [
            "model": model.isEmpty ? config.provider.defaultModel : model,
            "max_tokens": 512,
            "temperature": 0.1,
            "system": systemPrompt,
            "messages": [
                ["role": "user", "content": userPrompt]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw ServiceError.emptyResponse
        }
        let text = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
        guard !text.isEmpty else { throw ServiceError.emptyResponse }
        return text
    }

    /// 3. Google Gemini 原生 generateContent 协议
    private static func callGemini(
        systemPrompt: String,
        userPrompt: String,
        config: AIConfig,
        apiKey: String
    ) async throws -> String {
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveModel = model.isEmpty ? config.provider.defaultModel : model
        let url = try resolveGeminiEndpoint(baseURL: config.baseURL, model: effectiveModel)

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")

        let body: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]]
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": userPrompt]]
                ]
            ],
            "generationConfig": [
                "temperature": 0.1
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await executeRequest(request)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            throw ServiceError.emptyResponse
        }
        let text = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        guard !text.isEmpty else { throw ServiceError.emptyResponse }
        return text
    }

    // MARK: - URL 规范化与网络执行

    static func resolveOpenAIEndpoint(_ rawBase: String) throws -> URL {
        var cleaned = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        if !cleaned.lowercased().hasSuffix("/chat/completions") {
            cleaned += "/chat/completions"
        }
        guard let url = URL(string: cleaned), url.scheme != nil, url.host != nil else {
            throw ServiceError.invalidEndpointURL
        }
        return url
    }

    static func resolveAnthropicEndpoint(_ rawBase: String) throws -> URL {
        var cleaned = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        if !cleaned.lowercased().hasSuffix("/messages") {
            if cleaned.lowercased().hasSuffix("/v1") {
                cleaned += "/messages"
            } else {
                cleaned += "/v1/messages"
            }
        }
        guard let url = URL(string: cleaned), url.scheme != nil, url.host != nil else {
            throw ServiceError.invalidEndpointURL
        }
        return url
    }

    static func resolveGeminiEndpoint(baseURL: String, model: String) throws -> URL {
        var cleaned = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        let fullString: String
        if cleaned.contains(":generateContent") {
            fullString = cleaned
        } else {
            fullString = "\(cleaned)/models/\(model):generateContent"
        }
        guard let url = URL(string: fullString), url.scheme != nil, url.host != nil else {
            throw ServiceError.invalidEndpointURL
        }
        return url
    }

    private static func executeRequest(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errText = extractErrorMessage(from: data) ?? "请检查 API Key、模型名称与余额"
            throw ServiceError.httpError(http.statusCode, errText)
        }
        return data
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorDict = json["error"] as? [String: Any], let msg = errorDict["message"] as? String {
                return msg
            }
            if let msg = json["message"] as? String {
                return msg
            }
        }
        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? String(raw!.prefix(160)) : nil
    }

    // MARK: - 健壮 JSON 评分解析

    static func parseGradeResult(from rawText: String, maxScore: Double) throws -> AIGradeResult {
        var cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)

        // 剥离推理模型可能附带的 <think>...</think> 标签
        if let thinkRange = cleaned.range(of: #"<think>[\s\S]*?</think>"#, options: .regularExpression) {
            cleaned.removeSubrange(thinkRange)
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 剥离 markdown 代码块
        if cleaned.hasPrefix("```") {
            cleaned = cleaned
                .replacingOccurrences(of: #"^```[a-zA-Z]*\s*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\s*```$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 提取最外层 JSON 对象
        let jsonString: String
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}") , start <= end {
            jsonString = String(cleaned[start...end])
        } else {
            jsonString = cleaned
        }

        guard let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ServiceError.parseFailed(rawText)
        }

        let rawScore: Double?
        if let num = dict["score"] as? Double {
            rawScore = num
        } else if let num = dict["score"] as? Int {
            rawScore = Double(num)
        } else if let num = dict["score"] as? NSNumber {
            rawScore = num.doubleValue
        } else if let str = dict["score"] as? String {
            rawScore = QuestionBankImporter.parseScore(str)
        } else {
            rawScore = nil
        }

        guard let parsedScore = rawScore else {
            throw ServiceError.parseFailed(rawText)
        }

        let clamped = min(max(0, parsedScore), maxScore)
        let rounded = (clamped * 10).rounded() / 10
        let feedback = (dict["feedback"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "已完成评分。"

        return AIGradeResult(score: rounded, feedback: feedback.isEmpty ? "已完成评分。" : feedback)
    }
}
