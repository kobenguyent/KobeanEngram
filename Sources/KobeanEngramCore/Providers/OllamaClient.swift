import Foundation

/// Local Ollama HTTP client (`/api/tags` for auto-discovery + `/api/chat` NDJSON streaming).
public struct OllamaClient: Sendable {
    public init() {}

    public static func fetchInstalledModels(baseURL: String = "http://127.0.0.1:11434") async throws -> [String] {
        let trimmed = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmed)/api/tags") else {
            throw ProviderClientError.invalidBaseURL(baseURL)
        }

        var req = URLRequest(url: url)
        req.timeoutInterval = 3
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

    public func stream(
        request: ProviderTurnRequest,
        onDelta: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let trimmed = request.provider.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: "\(trimmed)/api/chat") else {
            throw ProviderClientError.invalidBaseURL(request.provider.baseURL)
        }

        var messagesPayload: [[String: String]] = []
        if !request.systemPrompt.isEmpty {
            messagesPayload.append(["role": "system", "content": request.systemPrompt])
        }
        for msg in request.history.suffix(16) {
            if msg.role == .user || msg.role == .assistant {
                messagesPayload.append(["role": msg.role.rawValue, "content": msg.content])
            }
        }
        messagesPayload.append(["role": "user", "content": request.userPrompt])

        let body: [String: Any] = [
            "model": request.provider.model,
            "messages": messagesPayload,
            "stream": true
        ]

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 240
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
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
