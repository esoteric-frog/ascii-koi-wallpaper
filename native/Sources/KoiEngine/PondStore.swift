import Foundation

/// Atomic JSON persistence for the single shared pond state in
/// `~/Library/Application Support/Koi Wallpaper/pond-state.json`.
public final class PondStore {
    public static var defaultURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support
            .appendingPathComponent("Koi Wallpaper", isDirectory: true)
            .appendingPathComponent("pond-state.json")
    }

    public let url: URL

    public init(url: URL = PondStore.defaultURL) {
        self.url = url
    }

    /// Loads saved pond state. Missing file returns empty state; corrupt JSON is backed up to `.bak`
    /// and returns a clean empty state without crashing.
    public func load() -> SavedPondState {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return SavedPondState.empty()
        }
        do {
            let data = try Data(contentsOf: url)
            var decoded = try JSONDecoder().decode(SavedPondState.self, from: data)
            decoded.sanitizeRareUniqueness()
            decoded.lilyPads = decoded.lilyPads.compactMap { pad in
                guard pad.x.isFinite, pad.y.isFinite, pad.size.isFinite, pad.screen >= 0 else { return nil }
                var p = pad
                p.x = clamp(p.x, 0, 1); p.y = clamp(p.y, 0, 1); p.size = clamp(p.size, 2, 8)
                return p
            }
            let padIds = Set(decoded.lilyPads.map(\.id))
            decoded.frogs.removeAll { !padIds.contains($0.padId) }
            for i in decoded.customFish.indices {
                decoded.customFish[i].swimSpeed = clamp(decoded.customFish[i].swimSpeed, FishSpec.speedRange.lowerBound, FishSpec.speedRange.upperBound)
            }
            decoded.backgroundFishCount = max(0, min(20, decoded.backgroundFishCount))
            decoded.activeSecondsSinceRare = max(0, decoded.activeSecondsSinceRare)
            decoded.nextRareTargetSeconds = max(5, decoded.nextRareTargetSeconds)
            return decoded
        } catch {
            writeBackupOnError()
            return SavedPondState.empty()
        }
    }

    /// Atomically writes `state` to disk after enforcing rare trophy uniqueness.
    public func save(_ state: SavedPondState) {
        var sanitized = state
        sanitized.sanitizeRareUniqueness()
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(sanitized) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    /// Distributes in-pond fish deterministically across `screenCount` displays so every
    /// named, custom, or rare fish appears on exactly one screen.
    public static func distribute(_ fish: [FishSpec], across screenCount: Int) -> [[FishSpec]] {
        guard screenCount > 0 else { return [] }
        var buckets = [[FishSpec]](repeating: [], count: screenCount)
        var idx = 0
        for spec in fish where spec.inPond {
            buckets[idx % screenCount].append(spec)
            idx += 1
        }
        return buckets
    }

    private func writeBackupOnError() {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        let stem = url.deletingPathExtension().lastPathComponent
        let stamp = Int(Date().timeIntervalSince1970)
        var backup = dir.appendingPathComponent("\(stem).corrupt-\(stamp).bak")
        if fm.fileExists(atPath: backup.path) {
            backup = dir.appendingPathComponent("\(stem).corrupt-\(stamp)-\(UUID().uuidString.prefix(6)).bak")
        }
        if fm.fileExists(atPath: url.path) {
            if (try? fm.copyItem(at: url, to: backup)) == nil {
                if let raw = try? Data(contentsOf: url) {
                    try? raw.write(to: backup, options: [.atomic])
                }
            }
        }
    }
}
