import Foundation

// MARK: - Server
struct ServerConfig: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var url: String          // e.g. http://192.168.1.30:1234
    var apiKey: String = ""

    init(id: UUID = UUID(), name: String, url: String, apiKey: String = "") {
        self.id = id
        self.name = name
        var u = (url as NSString).trimmingCharacters(in: .whitespacesAndNewlines)
        while u.hasSuffix("/") { u = String(u.dropLast()) }
        if u.hasSuffix("/v1") { u = String(u.dropLast(3)) }
        while u.hasSuffix("/") { u = String(u.dropLast()) }
        if !u.isEmpty { u += "/" }
        self.url = u
        self.apiKey = apiKey
    }
    var chatURL: URL?  { URL(string: url + "v1/chat/completions") }
    var modelsURL: URL? { URL(string: url + "v1/models") }
    var imagesURL: URL? { URL(string: url + "v1/images/generations") }
}

// MARK: - Model list entry
struct LLMModel: Identifiable, Codable, Hashable {
    let id: String
    var name: String?
}

// MARK: - Generation parameters (LM Studio sliders)
struct AssistantParams: Identifiable, Codable, Equatable {
    var id: String = "default"
    var temperature: Double = 0.7
    var topP: Double = 1.0
    var presencePenalty: Double = 0.0
    var frequencyPenalty: Double = 0.0
    var maxTokens: Int? = 2048
    var seed: Int64? = nil
}

// MARK: - Chat message (streaming tail is an assistant message with accumulating content)
struct ChatMessage: Identifiable, Codable {
    enum Role: String, Codable { case user, assistant, system }
    let id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
}

// MARK: - Persona (LM Mini "personas" + group-chat presets)
struct Persona: Identifiable, Codable, Equatable {
    let id: UUID
    var name: String
    var colorHex: String
    var systemPrompt: String

    init(id: UUID = UUID(), name: String, colorHex: String, systemPrompt: String) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.systemPrompt = systemPrompt
    }
}
