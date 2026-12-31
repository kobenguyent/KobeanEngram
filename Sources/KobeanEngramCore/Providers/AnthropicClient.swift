import Foundation

/// Streaming SSE client for Anthropic Claude Messages API (`/v1/messages`).
public struct AnthropicClient: Sendable {
    public init() {}

    public static func fetchAvailableModels(
        baseURL: String,
        apiKey: String?,
        customHeaders: [String: String] = [:]
    ) async throws -> [String] {
        guard let key = apiKey, !key.isEmpty else {
            throw ProviderClientError.missingAPIKey("Anthropic")
        }
        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmedBase)/models") else {
            throw ProviderClientError.invalidBaseURL(baseURL)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        for (header, value) in customHeaders where !header.isEmpty {
            req.setValue(value, forHTTPHeaderField: header)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ProviderClientError.invalidResponse("Failed to fetch Anthropic /models")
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
        return ids
    }

    public static func buildRequestBody(for request: ProviderTurnRequest) -> [String: Any] {
        let harness = request.provider.harness
        let historyLimit = max(0, harness.historyTurnLimit ?? 16)

        var messagesPayload: [[String: String]] = []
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
            "max_tokens": max(256, harness.maxTokens ?? 4096),
            "messages": messagesPayload,
            "stream": true
        ]
        if !request.systemPrompt.isEmpty {
            body["system"] = request.systemPrompt
        }
        if let temperature = harness.temperature {
            body["temperature"] = min(1.0, max(0.0, temperature))
        }
        return body
    }

    public func stream(
        request: ProviderTurnRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard let key = request.apiKey, !key.isEmpty else {
            throw ProviderClientError.missingAPIKey(request.provider.name)
        }

        let trimmedBase = request.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmedBase)/messages") else {
            throw ProviderClientError.invalidBaseURL(request.provider.baseURL)
        }

        let body = Self.buildRequestBody(for: request)
        let harness = request.provider.harness

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = TimeInterval(max(10, harness.timeoutSeconds ?? 180))
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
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
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let type = json["type"] as? String
        if type == "content_block_delta",
           let delta = json["delta"] as? [String: Any],
           let text = delta["text"] as? String {
            return text
        }
        return nil
    }
}
