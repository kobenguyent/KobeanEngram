import Foundation

/// Streaming SSE client for Google Gemini Generative Language REST API.
public struct GeminiAPIClient: Sendable {
    public init() {}

    public static func fetchAvailableModels(
        baseURL: String,
        apiKey: String?,
        customHeaders: [String: String] = [:]
    ) async throws -> [String] {
        guard let key = apiKey, !key.isEmpty else {
            throw ProviderClientError.missingAPIKey("Google Gemini API")
        }
        let trimmedBase = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmedBase)/models") else {
            throw ProviderClientError.invalidBaseURL(baseURL)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        for (header, value) in customHeaders where !header.isEmpty {
            req.setValue(value, forHTTPHeaderField: header)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ProviderClientError.invalidResponse("Failed to fetch Gemini /models")
        }
        return parseModelsResponse(data)
    }

    public static func parseModelsResponse(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["models"] as? [[String: Any]] else {
            return []
        }
        var ids: [String] = []
        var seen: Set<String> = []
        for item in list {
            if let methods = item["supportedGenerationMethods"] as? [String],
               !methods.contains("generateContent") {
                continue
            }
            guard let rawName = item["name"] as? String else { continue }
            let clean = rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
            let trimmed = clean.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seen.insert(trimmed).inserted {
                ids.append(trimmed)
            }
        }
        return ids.sorted()
    }

    public static func buildRequestBody(for request: ProviderTurnRequest) -> [String: Any] {
        let harness = request.provider.harness
        let historyLimit = max(0, harness.historyTurnLimit ?? 16)

        var contents: [[String: Any]] = []
        if historyLimit > 0 {
            for msg in request.history.suffix(historyLimit) {
                if msg.role == .user || msg.role == .assistant {
                    contents.append([
                        "role": msg.role == .assistant ? "model" : "user",
                        "parts": [["text": msg.content]]
                    ])
                }
            }
        }
        contents.append([
            "role": "user",
            "parts": [["text": request.userPrompt]]
        ])

        var body: [String: Any] = ["contents": contents]
        if !request.systemPrompt.isEmpty {
            body["systemInstruction"] = [
                "parts": [["text": request.systemPrompt]]
            ]
        }

        var generationConfig: [String: Any] = [:]
        if let temperature = harness.temperature {
            generationConfig["temperature"] = temperature
        }
        if let maxTokens = harness.maxTokens, maxTokens > 0 {
            generationConfig["maxOutputTokens"] = maxTokens
        }
        if !generationConfig.isEmpty {
            body["generationConfig"] = generationConfig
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
        let model = request.provider.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "\(trimmedBase)/models/\(model):streamGenerateContent?alt=sse") else {
            throw ProviderClientError.invalidBaseURL(request.provider.baseURL)
        }

        let body = Self.buildRequestBody(for: request)
        let harness = request.provider.harness

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = TimeInterval(max(10, harness.timeoutSeconds ?? 180))
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-goog-api-key")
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
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? nil : text
    }
}
