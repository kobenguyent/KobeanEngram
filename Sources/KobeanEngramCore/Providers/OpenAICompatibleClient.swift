import Foundation

/// Streaming SSE client for OpenAI, OpenRouter, and any OpenAI-compatible server
/// (Groq, DeepSeek, LM Studio, xAI, Together, vLLM, etc.).
public struct OpenAICompatibleClient: Sendable {
    public init() {}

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
        urlRequest.timeoutInterval = 180
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = request.apiKey, !key.isEmpty {
            urlRequest.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if request.provider.kind == .openRouter {
            urlRequest.setValue("KobeanEngram", forHTTPHeaderField: "X-Title")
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
