import Foundation
import Observation

/// Single source of truth for the whole app. `@MainActor` so all mutations
/// (including those from streaming continuations) happen on the main actor.
@MainActor
@Observable
final class AppState {

    // MARK: Persisted configuration
    private var servers: [ServerConfig] = [] { didSet { saveServers() } }
    private var personas: [Persona] = []     { didSet { savePersonas() } }
    private var params: AssistantParams = AssistantParams() { didSet { saveParams() } }

    // MARK: Active conversation
    var selectedServerID: UUID? {
        didSet { if let id = selectedServerID, !servers.contains(where: { $0.id == id }) { selectedServerID = nil } }
    }
    var selectedPersonaID: UUID?
    var selectedModelID: String = ""
    private(set) var models: [LLMModel] = []
    private(set) var messages: [ChatMessage] = []
    public private(set) var lastImages: [Data] = []

    // MARK: Aggregate counts (viewed from other files)
    public var serverCount: Int { servers.count }
    public var personaCount: Int { personas.count }

    // MARK: UI state
    public private(set) var isStreaming: Bool = false
    public private(set) var lastError: String?

    let client = OpenAICompatibleClient()
    private let memoryStore = LocalMemoryStore()
    public var memory: LocalMemory { memoryStore.load() }
    private var streamTask: Task<Void, Never>?

    // Persistence plumbing (declared up front so init() can use them)
    private var defaults: UserDefaults { .standard }

    // MARK: Init — load everything from disk
    init() {
        if let d = defaults.data(forKey: "aurora.servers"),
           let s = try? JSONDecoder().decode([ServerConfig].self, from: d) { servers = s }
        if let d = defaults.data(forKey: "aurora.personas"),
           let p = try? JSONDecoder().decode([Persona].self, from: d) { personas = p }
        if let d = defaults.data(forKey: "aurora.params"),
           let pr = try? JSONDecoder().decode(AssistantParams.self, from: d) { params = pr }
    }

    // MARK: - Server management
    func addServer(_ server: ServerConfig) { servers.append(server); saveServers() }
    func updateServer(_ server: ServerConfig) {
        if let i = servers.firstIndex(where: { $0.id == server.id }) { servers[i] = server; saveServers() }
    }
    func deleteServer(at offsets: IndexSet) {
        for o in offsets { servers.remove(at: o); saveServers() }
    }

    func selectServer(_ server: ServerConfig) {
        selectedServerID = server.id
        if let d = defaults.data(forKey: "aurora.chat.\(server.id)"),
           let loaded = try? JSONDecoder().decode([ChatMessage].self, from: d) {
            messages = loaded.filter { $0.role != .system }
        } else {
            messages = []
        }
        if personas.contains(where: { $0.id == selectedPersonaID }) == false && !personas.isEmpty {
            selectedPersonaID = personas.first?.id
        }
        Task { await fetchModels() }
    }

    func fetchModels() async {
        guard let serverID = selectedServerID, let s = servers.first(where: { $0.id == serverID }) else { return }
        do {
            let list = try await client.ping(server: s)
            models = list
            if list.contains(where: { $0.id == selectedModelID }) == false && !list.isEmpty {
                selectedModelID = list.first!.id
            }
        } catch { lastError = error.localizedDescription; models = [] }
    }

    // MARK: - Personas
    func savePersona(_ p: Persona) {
        if let i = personas.firstIndex(where: { $0.id == p.id }) { personas[i] = p } else { personas.append(p) }
        savePersonas()
    }
    func deletePersona(at offsets: IndexSet) {
        for o in offsets { personas.remove(at: o); savePersonas() }
        if let id = selectedPersonaID, !personas.contains(where: { $0.id == id }) {
            selectedPersonaID = personas.first?.id
        }
    }

    // MARK: - Chat
    func sendMessage(_ text: String) {
        guard let serverID = selectedServerID, servers.first(where: { $0.id == serverID }) != nil else {
            lastError = "Select a server first."; return
        }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        messages.append(ChatMessage(role: .user, content: t))
        startStreaming()
    }

    func sendImagePrompt(_ prompt: String) {
        guard let serverID = selectedServerID, servers.first(where: { $0.id == serverID }) != nil else {
            lastError = "Select a server first."; return
        }
        messages.append(ChatMessage(role: .user, content: "🖼️ \(prompt)"))
        Task {
            do { lastImages = try await client.images(server: currentServer!, prompt: prompt) }
            catch { lastError = error.localizedDescription; lastImages = [] }
        }
    }

    func regenerate() {
        guard selectedServerID != nil else { return }
        // drop trailing assistant messages and stream again from the remaining history
        while let last = messages.last, last.role == .assistant { messages.removeLast() }
        startStreaming()
    }

    // MARK: - Private helpers
    private var currentServer: ServerConfig? {
        guard let id = selectedServerID else { return nil }
        return servers.first(where: { $0.id == id })
    }

    private func personaSystem() -> String? {
        guard let id = selectedPersonaID, let p = personas.first(where: { $0.id == id }) else { return nil }
        return p.systemPrompt.isEmpty ? nil : p.systemPrompt
    }

    private func startStreaming() {
        guard let s = currentServer else { return }
        if models.isEmpty { Task { await fetchModels() } }
        isStreaming = true
        lastError = nil

        // reserve one assistant tail we can update in place during generation
        if messages.last?.role != .assistant {
            messages.append(ChatMessage(role: .assistant, content: ""))
        }

        streamTask = Task { @MainActor in
            do {
                let updates = try await client.chat(server: s,
                                                    messages: messages,
                                                    system: personaSystem(),
                                                    model: selectedModelID,
                                                    params: params)
                if let first = updates.first {
                    if let idx = messages.lastIndex(where: { $0.role == .assistant }) {
                        if first.content.trimmingCharacters(in: .whitespaces).isEmpty == false {
                            messages[idx] = first
                        } else if messages.count > 1 {
                            messages.removeLast()
                        }
                    } else {
                        messages.append(first)
                    }
                }
            } catch { lastError = error.localizedDescription }

            isStreaming = false
            if let serverID = selectedServerID { saveChat(for: serverID) }
        }
    }

    // MARK: - Persistence (chat history is per-server)
    private func saveChat(for serverID: UUID) {
        if let d = try? JSONEncoder().encode(messages) {
            UserDefaults.standard.set(d, forKey: "aurora.chat.\(serverID)")
        }
    }
    private func saveServers() { if let d = try? JSONEncoder().encode(servers) { defaults.set(d, forKey: "aurora.servers") } }
    private func savePersonas() { if let d = try? JSONEncoder().encode(personas) { defaults.set(d, forKey: "aurora.personas") } }
    private func saveParams() { if let d = try? JSONEncoder().encode(params) { defaults.set(d, forKey: "aurora.params") } }
}
