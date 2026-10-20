# 🦆 Aurora

An iOS app that does everything **LM Mini** / the "Locally AI" LM Studio companion does —
chat with your local models, full response **streaming** — plus extras (personas & group
chat, OpenAI-compatible image generation, on-device memory recall, server/model picker).

Built with SwiftUI. Talks to any **OpenAI-compatible** endpoint (LM Studio, Ollama,
vLLM, llama.cpp server, etc.), so it works with whatever local model stack you run.

---

## Features

| Capability | Notes |
| --- | --- |
| Local model chat | Any OpenAI-compatible `/v1/chat/completions` endpoint |
| Streaming responses | Full SSE-style response streaming to the UI |
| Model picker | Auto-discovers `/v1/models` from each server |
| Personas & group chat | System-prompt personas you save locally |
| Image generation | OpenAI-compatible `/v1/images/generations` |
| On-device memory | Local recall store — no data leaves the device |
| Server / model UI | Add, edit, delete local servers + models |

## Stack

- **SwiftUI** · Swift 5.0 target · iOS 17.0+
- **XcodeGen** (`project.yml`) — generates `Aurora.xcodeproj`
- Core files live in `Source/`:

| File | Role |
| --- | --- |
| `AppModels.swift` | `ServerConfig`, `LLMModel`, `AssistantParams` (chat / image / search settings) |
| `OpenAICompatibleClient.swift` | SSE client — `ping()`, streaming `chat(...)`, image generation |
| `LocalMemoryStore.swift` | On-device recall (ChatDB-style vector store) |
| `AppState.swift` | Single source of truth (`@MainActor @Observable`) — servers, personas, chat |
| `AuroraApp.swift` | SwiftUI entry point / UI shell |

## Build & run (Simulator — no Apple account needed)

```bash
cd AuroraChat
xcodegen generate              # regenerates Aurora.xcodeproj from project.yml
xcodebuild build -scheme Aurora -sdk iphonesimulator
```

## Build & run (Real iPhone)

Requires an Apple Developer account + a **Development** provisioning team on the Mac.

1. Open `Aurora.xcodeproj` in Xcode.
2. Select the **Aurora** target → *General* → pick your **Team** (e.g. `franzferdinan51@hotmail.com`, Team ID `5558AUQC27`).
3. Connect your iPhone (Trust this Computer), pick it as the run destination, and hit **▶ Run**.

One-command build:

```bash
xcodebuild build -scheme Aurora -sdk iphoneos \
  -signingIdentity "Apple Development" \
  -signingTeam "5558AUQC27" \
  PROVISIONING_PROFILE_SPECIFIER=""
```

## Configure a server

1. Start a local model (e.g. LM Studio at `http://localhost:1234`).
2. In Aurora, add a server: **Name**, **URL** (`http://localhost:1234/v1`), and your **API key**
   (LM Studio's local server typically uses `ollama` as a placeholder key).
3. Hit **Sync** → it discovers available models → pick one and chat with streaming.

## License

MIT — see `LICENSE`.
