import Foundation

public struct HighScoreEntry: Codable, Equatable, Sendable {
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
    public private(set) var entries: [HighScoreEntry]
    private let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let url = fileURL {
            self.fileURL = url
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Fortress", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("highscores.json")
        }
        if let data = try? Data(contentsOf: self.fileURL),
           let loaded = try? JSONDecoder().decode([HighScoreEntry].self, from: data),
           !loaded.isEmpty {
            self.entries = Array(loaded.sorted { $0.score > $1.score }.prefix(Self.maxEntries))
        } else {
            self.entries = FortressData.defaultHighScores.map {
                HighScoreEntry(score: $0.score, name: $0.name)
            }
        }
    }

    public var highest: Int {
        entries.first?.score ?? 0
    }

    public func qualifies(_ score: Int) -> Bool {
        guard score > 0 else { return false }
        if entries.count < Self.maxEntries { return true }
        return score > (entries.last?.score ?? 0)
    }

    @discardableResult
    public func insert(score: Int, name: String) -> Int? {
        guard qualifies(score) else { return nil }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = clean.isEmpty ? "PILOT" : String(clean.prefix(15))
        let entry = HighScoreEntry(score: score, name: finalName)
        entries.append(entry)
        entries.sort { $0.score > $1.score }
        if entries.count > Self.maxEntries {
            entries = Array(entries.prefix(Self.maxEntries))
        }
        save()
        return entries.firstIndex { $0 == entry }
    }

    public func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal in case sandbox denies write in tests.
        }
    }
}
