import SwiftUI

@main
struct AuroraApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
        }
    }
}

// MARK: - Root tabs

struct RootView: View {
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            ChatView(goServers: { tab = 1 })
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right") }
                .tag(0)
            ServersView()
                .tabItem { Label("Servers", systemImage: "server.rack") }
                .tag(1)
            PersonasView()
                .tabItem { Label("Personas", systemImage: "person.2") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(3)
        }
    }
}

// MARK: - Chat

struct ChatView: View {
    @Environment(AppState.self) private var state
    var goServers: () -> Void
    @State private var input = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pickerBar
                Divider()
                if let err = state.lastError {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                messageList
                if !state.lastImages.isEmpty { imageStrip }
                inputBar
            }
            .navigationTitle("Aurora")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { state.regenerate() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(state.isStreaming || state.messages.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { state.clearChat() } label: { Image(systemName: "square.and.pencil") }
                }
            }
        }
    }

    private var pickerBar: some View {
        HStack(spacing: 10) {
            Menu {
                if state.servers.isEmpty {
                    Button("Add a server…") { goServers() }
                }
                ForEach(state.servers) { s in
                    Button(s.name) { state.selectServer(s) }
                }
            } label: {
                Label(currentServerName, systemImage: "server.rack")
                    .font(.subheadline)
                    .lineLimit(1)
            }
            Spacer()
            Menu {
                if state.models.isEmpty {
                    Button("No models — tap refresh") { Task { await state.fetchModels() } }
                }
                ForEach(state.models) { m in
                    Button(m.id) { state.selectedModelID = m.id }
                }
            } label: {
                Label(state.selectedModelID.isEmpty ? "Model" : state.selectedModelID,
                      systemImage: "cpu")
                    .font(.subheadline)
                    .lineLimit(1)
            }
            Button { Task { await state.fetchModels() } } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
            }
            .disabled(state.selectedServerID == nil)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var currentServerName: String {
        guard let id = state.selectedServerID,
              let s = state.servers.first(where: { $0.id == id }) else { return "No server" }
        return s.name
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if state.messages.isEmpty {
                        ContentUnavailableView(
                            "No messages yet",
                            systemImage: "bubble.left.and.bubble.right",
                            description: Text(state.selectedServerID == nil
                                ? "Add a server in the Servers tab, select it, then chat."
                                : "Type below to start chatting with \(state.selectedModelID)."))
                            .padding(.top, 60)
                    }
                    ForEach(state.messages) { m in
                        messageBubble(m).id(m.id)
                    }
                }
                .padding(12)
            }
            .onChange(of: state.messages.count) { _, _ in scrollToEnd(proxy) }
            .onChange(of: state.messages.last?.content) { _, _ in scrollToEnd(proxy) }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        if let last = state.messages.last {
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(last.id, anchor: .bottom) }
        }
    }

    private func messageBubble(_ m: ChatMessage) -> some View {
        HStack {
            if m.role == .user { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.role == .user ? "You" : "Assistant")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if m.content.isEmpty && state.isStreaming {
                    ProgressView().controlSize(.small)
                } else {
                    Text(m.content)
                        .textSelection(.enabled)
                }
            }
            .padding(10)
            .background(m.role == .user ? Color.accentColor.opacity(0.18)
                                        : Color.secondary.opacity(0.14))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            if m.role != .user { Spacer(minLength: 40) }
        }
    }

    private var imageStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(state.lastImages.enumerated()), id: \.offset) { _, data in
                    if let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 120, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(.horizontal, 12)
        }
        .frame(height: 132)
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message…", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.roundedBorder)
            Button {
                let t = input; input = ""
                state.sendImagePrompt(t)
            } label: { Image(systemName: "photo") }
            .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || state.selectedServerID == nil)
            .help("Generate an image from the prompt")
            if state.isStreaming {
                Button { state.stopStreaming() } label: {
                    Image(systemName: "stop.circle.fill").font(.title3)
                }
            } else {
                Button {
                    let t = input; input = ""
                    state.sendMessage(t)
                } label: { Image(systemName: "arrow.up.circle.fill").font(.title3) }
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || state.selectedServerID == nil)
            }
        }
        .padding(10)
    }
}

// MARK: - Servers

struct ServersView: View {
    @Environment(AppState.self) private var state
    @State private var editing: ServerConfig?
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                if state.servers.isEmpty {
                    Text("No servers yet. Add your LM Studio / Ollama / llama.cpp server to start chatting.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(state.servers) { s in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.headline)
                            Text(s.url).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if state.selectedServerID == s.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        Button { editing = s } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { state.selectServer(s) }
                }
                .onDelete { state.deleteServer(at: $0) }
            }
            .navigationTitle("Servers")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                ServerFormView(existing: nil) { state.addServer($0) }
            }
            .sheet(item: $editing) { s in
                ServerFormView(existing: s) { state.updateServer($0) }
            }
        }
    }
}

struct ServerFormView: View {
    @Environment(\.dismiss) private var dismiss
    let existing: ServerConfig?
    var onSave: (ServerConfig) -> Void
    @State private var name = ""
    @State private var url = ""
    @State private var apiKey = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Server") {
                    TextField("Name", text: $name)
                    TextField("URL", text: $url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("API key (optional)", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section {
                    Text("Enter the base address with or without /v1 — both work. Examples:\n• http://100.68.208.113:1234 (LM Studio over Tailscale)\n• http://192.168.1.30:1234 (LM Studio on your LAN)\n• http://localhost:11434 (Ollama via tunnel)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(existing == nil ? "Add Server" : "Edit Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let cfg = ServerConfig(id: existing?.id ?? UUID(),
                                               name: name.isEmpty ? "Server" : name,
                                               url: url, apiKey: apiKey)
                        onSave(cfg)
                        dismiss()
                    }
                    .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let e = existing { name = e.name; url = e.url; apiKey = e.apiKey }
            }
        }
    }
}

// MARK: - Personas

struct PersonasView: View {
    @Environment(AppState.self) private var state
    @State private var editing: Persona?
    @State private var showingAdd = false

    var body: some View {
        NavigationStack {
            List {
                if state.personas.isEmpty {
                    Text("Personas are saved system prompts. Add one, tap to activate it for chat.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(state.personas) { p in
                    HStack(spacing: 10) {
                        Circle().fill(Color(hex: p.colorHex)).frame(width: 14, height: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(.headline)
                            Text(p.systemPrompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        if state.selectedPersonaID == p.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                        Button { editing = p } label: { Image(systemName: "pencil") }
                            .buttonStyle(.borderless)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { state.selectedPersonaID = p.id }
                }
                .onDelete { state.deletePersona(at: $0) }
            }
            .navigationTitle("Personas")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                PersonaFormView(existing: nil) { state.savePersona($0) }
            }
            .sheet(item: $editing) { p in
                PersonaFormView(existing: p) { state.savePersona($0) }
            }
        }
    }
}

struct PersonaFormView: View {
    @Environment(\.dismiss) private var dismiss
    let existing: Persona?
    var onSave: (Persona) -> Void
    @State private var name = ""
    @State private var prompt = ""
    @State private var colorHex = "#5B8DEF"
    private let swatches = ["#5B8DEF", "#E5484D", "#30A46C", "#F5B544", "#8E4EC6", "#12A594"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Section("Color") {
                    HStack(spacing: 12) {
                        ForEach(swatches, id: \.self) { hex in
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 26, height: 26)
                                .overlay(Circle().stroke(Color.primary, lineWidth: colorHex == hex ? 2 : 0))
                                .onTapGesture { colorHex = hex }
                        }
                    }
                }
                Section("System prompt") {
                    TextEditor(text: $prompt).frame(minHeight: 140)
                }
            }
            .navigationTitle(existing == nil ? "Add Persona" : "Edit Persona")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(Persona(id: existing?.id ?? UUID(), name: name.isEmpty ? "Persona" : name,
                                       colorHex: colorHex, systemPrompt: prompt))
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let e = existing { name = e.name; prompt = e.systemPrompt; colorHex = e.colorHex }
            }
        }
    }
}

// MARK: - Settings (generation params + on-device memory)

struct SettingsView: View {
    @Environment(AppState.self) private var state
    @State private var draft = AssistantParams()
    @State private var limitTokens = false
    @State private var identity = ""
    @State private var factsText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Generation") {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.2f", draft.temperature)).foregroundStyle(.secondary)
                    }
                    Slider(value: $draft.temperature, in: 0...2, step: 0.05)
                    HStack {
                        Text("Top P")
                        Spacer()
                        Text(String(format: "%.2f", draft.topP)).foregroundStyle(.secondary)
                    }
                    Slider(value: $draft.topP, in: 0...1, step: 0.05)
                    HStack {
                        Text("Presence penalty")
                        Spacer()
                        Text(String(format: "%.1f", draft.presencePenalty)).foregroundStyle(.secondary)
                    }
                    Slider(value: $draft.presencePenalty, in: -2...2, step: 0.1)
                    HStack {
                        Text("Frequency penalty")
                        Spacer()
                        Text(String(format: "%.1f", draft.frequencyPenalty)).foregroundStyle(.secondary)
                    }
                    Slider(value: $draft.frequencyPenalty, in: -2...2, step: 0.1)
                    Toggle("Limit max tokens", isOn: $limitTokens)
                    if limitTokens {
                        Stepper("Max tokens: \(draft.maxTokens ?? 2048)",
                                value: Binding(get: { draft.maxTokens ?? 2048 },
                                               set: { draft.maxTokens = $0 }),
                                in: 128...32768, step: 128)
                    }
                }
                Section {
                    Text("These values are sent with every chat request.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("On-device memory") {
                    TextField("Identity — who you are", text: $identity)
                    TextField("Facts (one per line)", text: $factsText, axis: .vertical)
                        .lineLimit(3...8)
                    Button("Save memory") {
                        let facts = factsText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        state.updateMemory(identity: identity, facts: facts)
                    }
                    Text("Stored only on this device. Identity is always shared with the model; facts are recalled when they match your message.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                draft = state.params
                limitTokens = draft.maxTokens != nil
                let m = state.memory
                identity = m.identity
                factsText = m.facts.joined(separator: "\n")
            }
            .onChange(of: draft) { _, newValue in state.updateParams(newValue) }
            .onChange(of: limitTokens) { _, on in
                draft.maxTokens = on ? (draft.maxTokens ?? 2048) : nil
            }
        }
    }
}

// MARK: - Helpers

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s = String(s.dropFirst()) }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
