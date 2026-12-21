import BBCHighScores
import Foundation

public struct HighScoreEntry: BBCHighScoreRecord {
    public var score: Int
    public var name: String

    public init(score: Int, name: String) {
        self.score = score
        self.name = name
    }
}

/// Manages "The terrific ten..." high-score table (&3d10), seeded with the
/// original 1983 alternating Amcom / Mat Newman defaults (10,000 down to 1,000).
public final class HighScores {
    public static let maxEntries = 10
    private let store: BBCHighScoreStore<HighScoreEntry>

    public var entries: [HighScoreEntry] { store.entries }
    public var highest: Int { store.highest }

    public init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? BBCHighScoreStore<HighScoreEntry>.defaultURL(appFolder: "Fortress")
        let seed = FortressData.defaultHighScores.map {
            HighScoreEntry(score: $0.score, name: $0.name)
        }
        self.store = BBCHighScoreStore(
            fileURL: resolvedURL,
            maxEntries: Self.maxEntries,
            defaultHighest: 0,
            seed: seed
        )
    }

    public func qualifies(_ score: Int) -> Bool {
        store.qualifies(score)
    }

    @discardableResult
    public func insert(score: Int, name: String) -> Int? {
        guard store.qualifies(score) else { return nil }
        let finalName = BBCHighScoreStore<HighScoreEntry>.sanitizeName(name, maxLength: 15, fallback: "PILOT")
        return store.insert(HighScoreEntry(score: score, name: finalName))
    }

    public func save() {
        store.save()
    }
}
