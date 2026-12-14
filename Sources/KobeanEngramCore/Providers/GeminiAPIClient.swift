import Foundation

/// Streaming SSE client for Google Gemini Generative Language REST API.
public struct GeminiAPIClient: Sendable {
    public init() {}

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

        var contents: [[String: Any]] = []
        for msg in request.history.suffix(16) {
            if msg.role == .user || msg.role == .assistant {
                contents.append([
                    "role": msg.role == .assistant ? "model" : "user",
                    "parts": [["text": msg.content]]
                ])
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

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 180
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue(key, forHTTPHeaderField: "x-goog-api-key")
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
