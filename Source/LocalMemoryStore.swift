import Foundation

/// On-device chat memory: persisted user facts + keyword "search" over messages.
struct LocalMemory: Codable {
    var identity: String = ""          // "who the user is" that the AI remembers
    var facts: [String] = []           // curated facts about the user / context
}

/// Simple, private, on-device recall. No network, no cloud — matches LM Mini's
/// "on-device semantic search" idea with exact keyword matching.
final class LocalMemoryStore {
    private let key = "aurora.localmemory"

    func load() -> LocalMemory {
        guard let d = UserDefaults.standard.data(forKey: key),
              let m = try? JSONDecoder().decode(LocalMemory.self, from: d) else { return LocalMemory() }
        return m
    }
    func save(_ m: LocalMemory) {
        if let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// Return facts that mention any token of the query (case-insensitive).
    func matches(for query: String, in facts: [String]) -> [String] {
        let q = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return facts.filter { f in
            let fl = f.lowercased()
            return q.allSatisfy { fl.contains($0) && $0.count > 1 }
        }
    }
}
