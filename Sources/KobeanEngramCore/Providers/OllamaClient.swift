import Foundation

/// Local Ollama HTTP client (`/api/tags` for auto-discovery + `/api/chat` NDJSON streaming).
public struct OllamaClient: Sendable {
    public init() {}

    public static func fetchInstalledModels(
        baseURL: String = "http://127.0.0.1:11434",
        customHeaders: [String: String] = [:]
    ) async throws -> [String] {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmed)/api/tags") else {
            throw ProviderClientError.invalidBaseURL(baseURL)
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        for (header, value) in customHeaders where !header.isEmpty {
            req.setValue(value, forHTTPHeaderField: header)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ProviderClientError.invalidResponse("Ollama /api/tags failed")
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { $0["name"] as? String }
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

        var options: [String: Any] = [:]
        if let temperature = harness.temperature {
            options["temperature"] = temperature
        }
        if let maxTokens = harness.maxTokens, maxTokens > 0 {
            options["num_predict"] = maxTokens
        }
        if !options.isEmpty {
            body["options"] = options
        }
        return body
    }

    public func stream(
        request: ProviderTurnRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let trimmed = request.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmed)/api/chat") else {
            throw ProviderClientError.invalidBaseURL(request.provider.baseURL)
        }

        let body = Self.buildRequestBody(for: request)
        let harness = request.provider.harness

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = TimeInterval(max(10, harness.timeoutSeconds ?? 240))
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (header, value) in harness.customHeaders where !header.isEmpty {
            urlRequest.setValue(value, forHTTPHeaderField: header)
        }
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
        guard let http = response as? HTTPURLResponse else {
            throw ProviderClientError.invalidResponse("Non-HTTP Ollama response")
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
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard let delta = Self.extractNDJSONDelta(from: line) else { continue }
            accumulated += delta
            onDelta(delta)
        }
        return accumulated
    }

    public static func extractNDJSONDelta(from line: String) -> String? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any],
              let content = message["content"] as? String,
              !content.isEmpty else {
            return nil
        }
        return content
    }
}
