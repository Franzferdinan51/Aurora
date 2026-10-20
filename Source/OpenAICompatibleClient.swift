import Foundation

/// Talks to any OpenAI-compatible server (LM Studio, Ollama, llama.cpp, vLLM)
/// over the `/v1/*` endpoints, with true SSE streaming for chat.
final class OpenAICompatibleClient {

    // MARK: - Get models  ->  GET /v1/models
    func ping(server: ServerConfig) async throws -> [LLMModel] {
        guard let url = server.modelsURL else { throw APIError.badServer }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = json["data"] as? [[String: Any]] else { throw APIError.noModels }
        let models = arr.compactMap { item -> LLMModel? in
            guard let id = item["id"] as? String else { return nil }
            return LLMModel(id: id, name: item["name"] as? String ?? item["id"] as? String)
        }
        if models.isEmpty { throw APIError.noModels }
        return models
    }

    // MARK: - Streaming chat  ->  POST /v1/chat/completions (stream:true)
    /// Streams tokens via SSE. `onUpdate` is called with the full accumulated
    /// assistant text each time it grows. Returns the final text.
    func chat(server: ServerConfig,
              messages: [ChatMessage],
              system: String? = nil,
              model: String,
              params: AssistantParams,
              onUpdate: @escaping (String) -> Void) async throws -> String {

        guard let url = server.chatURL else { throw APIError.badServer }
        var body: [String: Any] = [
            "stream": true,
            "model": model,
            "temperature": params.temperature,
            "top_p": params.topP,
            "presence_penalty": params.presencePenalty,
            "frequency_penalty": params.frequencyPenalty
        ]
        if let mt = params.maxTokens { body["max_tokens"] = mt }
        if let seed = params.seed { body["seed"] = seed }

        var apiMessages: [[String: Any]] = []
        if let system, !system.trimmingCharacters(in: .whitespaces).isEmpty {
            apiMessages.append(["role": "system", "content": system])
        }
        for m in messages {
            apiMessages.append(["role": m.role.rawValue.lowercased(), "content": m.content])
        }
        body["messages"] = apiMessages

        guard let payload = try? JSONSerialization.data(withJSONObject: body) else {
            throw APIError.badServer
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        req.httpBody = payload

        let (bytes, response) = try await URLSession.shared.bytes(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode)
        }

        var accumulated = ""
        var reasoning = ""
        for try await line in bytes.lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("data:") else { continue }
            let payloadStr = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if payloadStr.isEmpty || payloadStr == "[DONE]" { continue }
            guard let obj = try? JSONSerialization.jsonObject(with: Data(payloadStr.utf8)) as? [String: Any],
                  let choices = obj["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let delta = first["delta"] as? [String: Any] else { continue }
            if let c = delta["content"] as? String, !c.isEmpty {
                accumulated += c
                onUpdate(accumulated)
            } else if let r = delta["reasoning_content"] as? String, !r.isEmpty {
                reasoning += r
            }
        }
        // Reasoning models that never emit content fall back to their trace
        // rather than returning an empty bubble.
        return accumulated.isEmpty ? reasoning : accumulated
    }

    // MARK: - Image generation  ->  POST /v1/images/generations
    func images(server: ServerConfig, prompt: String, n: Int = 1, size: String = "1024x1024") async throws -> [Data] {
        guard let url = server.imagesURL else { throw APIError.badServer }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !server.apiKey.isEmpty {
            req.setValue("Bearer " + server.apiKey, forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["model": "", "prompt": prompt, "n": n, "size": size].filter { !($0.value is String && ($0.value as! String).isEmpty) })

        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.httpStatus(http.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = json["data"] as? [[String: Any]] else { return [] }
        return arr.compactMap { ($0["b64_json"] as? String).flatMap { Data(base64Encoded: $0) } }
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
