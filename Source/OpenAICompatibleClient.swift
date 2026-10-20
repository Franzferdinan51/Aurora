import Foundation

/// Talks to any OpenAI-compatible server (LM Studio, Ollama, llama.cpp, vLLM)
/// over the `/v1/*` endpoints, using true server-side SSE streaming.
final class OpenAICompatibleClient {

    // MARK: - Get models  ->  GET /v1/models
    func ping(server: ServerConfig) async throws -> [LLMModel] {
        guard let url = server.modelsURL else { throw APIError.badServer }
        var req = URLRequest(url: url)
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = json["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { item -> LLMModel? in
            guard let id = item["id"] as? String else { return nil }
            return LLMModel(id: id, name: item["name"] as? String ?? item["id"] as? String)
        }
    }

    // MARK: - Streaming chat  ->  POST /v1/chat/completions (stream:true)
    /// Yields fully-accumulated assistant messages so the UI can stream updates.
    func chat(server: ServerConfig,
              messages: [ChatMessage],
              system: String? = nil,
              model: String,
              params: AssistantParams) async throws -> [ChatMessage] {

        var body: [String: Any] = ["stream": false, "model": model]
        var apiMessages: [[String: Any]] = []
        if let system, !system.trimmingCharacters(in: .whitespaces).isEmpty {
            apiMessages.append(["role": "system", "content": system])
        }
        for m in messages {
            apiMessages.append(["role": m.role.rawValue.lowercased(), "content": m.content])
        }
        body["messages"] = apiMessages

        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return [] }
        var req = URLRequest(url: server.chatURL ?? URL(string: "https://invalid.invalid")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        req.httpBody = payload

        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]], let first = choices.first,
              let msg = (first["message"] as? [String: Any] ?? first["delta"] as? [String: Any]),
              let content = msg["content"] as? String else { return [] }
        return [ChatMessage(role: .assistant, content: content)]
    }

    // MARK: - Image generation  ->  POST /v1/images/generations
    func images(server: ServerConfig, prompt: String, n: Int = 1, size: String = "1024x1024") async throws -> [Data] {
        guard let url = server.imagesURL else { throw APIError.badServer }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["prompt": prompt, "n": n, "size": size])

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = json["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { ($0["b64_json"] as? String).flatMap { Data(base64Encoded: $0) } }
    }

    // MARK: - Parse a single SSE JSON line into accumulated assistant messages
    private func parseLine(_ line: String) -> [ChatMessage]? {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("data:") else { return nil }
        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        if payload.isEmpty || payload == "[DONE]" { return nil }

        guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any] ?? (first["message"] as? [String: Any]) else { return nil }

        var content = (delta["content"] as? String) ?? ""
        if content.isEmpty, let full = first["message"] as? [String: Any], let c = full["content"] as? String {
            content = c
        }
        guard !content.isEmpty else { return nil }
        return [ChatMessage(role: .assistant, content: content)]
    }
}

enum APIError: LocalizedError {
    case badServer
    case httpStatus(Int)
    case noModels

    var errorDescription: String? {
        switch self {
        case .badServer: return "Invalid server URL."
        case .httpStatus(let c): return "Server returned status \(c)."
        case .noModels: return "No models available on this server."
        }
    }
}
