import Foundation

/// Streaming SSE client for OpenAI, OpenRouter, and any OpenAI-compatible server
/// (Groq, DeepSeek, LM Studio, xAI, Together, vLLM, etc.).
public struct OpenAICompatibleClient: Sendable {
    public init() {}

    public static func fetchAvailableModels(
        baseURL: String,
        apiKey: String?,
        customHeaders: [String: String] = [:]
    ) async throws -> [String] {
        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmedBase)/models") else {
            throw ProviderClientError.invalidBaseURL(baseURL)
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        if let key = apiKey, !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        for (header, value) in customHeaders where !header.isEmpty {
            req.setValue(value, forHTTPHeaderField: header)
        }

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ProviderClientError.invalidResponse("Failed to fetch /models from \(trimmedBase)")
        }
        return parseModelsResponse(data)
    }

    public static func parseModelsResponse(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else {
            return []
        }
        var ids: [String] = []
        var seen: Set<String> = []
        for item in list {
            guard let id = item["id"] as? String else { continue }
            let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                ids.append(trimmed)
            }
        }
        return ids.sorted()
    }

    public static func buildRequestBody(for request: ProviderTurnRequest) -> [String: Any] {
        let harness = request.provider.harness
        let historyLimit = max(0, harness.historyTurnLimit ?? 16)

        var messagesPayload: [[String: String]] = []
        if !request.systemPrompt.isEmpty {
            messagesPayload.append(["role": "system", "content": request.systemPrompt])
        }
        if historyLimit > 0 {
            for msg in request.history.suffix(historyLimit) {
                if msg.role == .user || msg.role == .assistant {
                    messagesPayload.append(["role": msg.role.rawValue, "content": msg.content])
                }
            }
        }
        messagesPayload.append(["role": "user", "content": request.userPrompt])

        var body: [String: Any] = [
            "model": request.provider.model,
            "messages": messagesPayload,
            "stream": true
        ]
        if let temperature = harness.temperature {
            body["temperature"] = temperature
        }
        if let maxTokens = harness.maxTokens, maxTokens > 0 {
            body["max_tokens"] = maxTokens
        }
        if let reasoning = mappedReasoningEffort(harness.reasoningEffort, model: request.provider.model, kind: request.provider.kind) {
            body["reasoning_effort"] = reasoning
        }
        return body
    }

    private static func mappedReasoningEffort(
        _ effort: ReasoningEffort,
        model: String,
        kind: ProviderKind
    ) -> String? {
        guard effort != .harnessDefault, effort != .none else { return nil }
        let lowered = model.lowercased()
        let isReasoningModel = lowered.hasPrefix("o1")
            || lowered.hasPrefix("o3")
            || lowered.hasPrefix("o4")
            || lowered.contains("/o1")
            || lowered.contains("/o3")
            || lowered.contains("/o4")
            || lowered.contains("gpt-5")
            || lowered.contains("deepseek-r1")
            || lowered.contains("reasoning")
        guard isReasoningModel || kind == .openRouter else { return nil }
        switch effort {
        case .low: return "low"
        case .medium: return "medium"
        case .high, .xhigh, .max: return "high"
        default: return nil
        }
    }

    public func stream(
        request: ProviderTurnRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        if request.provider.kind.requiresAPIKey {
            guard let key = request.apiKey, !key.isEmpty else {
                throw ProviderClientError.missingAPIKey(request.provider.name)
            }
        }

        let trimmedBase = request.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmedBase)/chat/completions") else {
            throw ProviderClientError.invalidBaseURL(request.provider.baseURL)
        }

        let body = Self.buildRequestBody(for: request)
        let harness = request.provider.harness

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = TimeInterval(max(10, harness.timeoutSeconds ?? 180))
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = request.apiKey, !key.isEmpty {
            urlRequest.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if request.provider.kind == .openRouter {
            urlRequest.setValue("KobeanEngram", forHTTPHeaderField: "X-Title")
        }
        for (header, value) in harness.customHeaders where !header.isEmpty {
            urlRequest.setValue(value, forHTTPHeaderField: header)
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw ProviderClientError.invalidResponse("Non-HTTP response")
        }

        if !(200...299).contains(http.statusCode) {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line + "\n"
                if errorBody.count > 1000 { break }
            }
            throw ProviderClientError.httpError(http.statusCode, errorBody)
        }

        var accumulated = ""
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            guard let delta = Self.extractSSEDelta(from: rawLine) else { continue }
            accumulated += delta
            onDelta(delta)
        }
        return accumulated
    }

    public static func extractSSEDelta(from line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" || payload.isEmpty { return nil }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first else {
            return nil
        }
        if let delta = first["delta"] as? [String: Any],
           let content = delta["content"] as? String {
            return content
        }
        if let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content
        }
        return nil
    }
}
