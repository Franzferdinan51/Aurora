import SwiftUI

@main
struct AuroraApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 18) {
                Text("Aurora")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(.tint)

                Text("\(appState.serverCount) server(s) · \(appState.personaCount) persona(s)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if let err = appState.lastError {
                    Text(err).foregroundStyle(.red)
                }

                HStack(spacing: 12) {
                    Button("Refresh models") { Task { await appState.fetchModels() } }
                        .buttonStyle(.borderedProminent)
                    if !appState.models.isEmpty {
                        Text("model: \(appState.selectedModelID)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(
                    colors: [.indigo, .purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .foregroundStyle(.white)
        }
    }
}
