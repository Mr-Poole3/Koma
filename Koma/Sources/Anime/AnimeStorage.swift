import Foundation

/// 动漫追番与观看历史本地持久化（复用 KVStore SQLite 库）
final class AnimeStorage {
    static let shared = AnimeStorage()

    private let favoritesKey = "anime.favorites.v1"
    private let historyKey = "anime.history.v1"
    private let maxHistory = 100

    private init() {}

    // MARK: - Favorites (追番)

    func favorites() -> [AnimeFavoriteItem] {
        guard let raw = KVStore.shared.get(favoritesKey) as? String,
              let data = raw.data(using: .utf8),
              let items = try? JSONDecoder().decode([AnimeFavoriteItem].self, from: data) else {
            return []
        }
        return items.sorted { $0.addedAt > $1.addedAt }
    }

    func isFavorite(subjectId: Int) -> Bool {
        favorites().contains { $0.subject.id == subjectId }
    }

    func toggleFavorite(_ subject: AnimeSubject) -> Bool {
        var list = favorites()
        if let idx = list.firstIndex(where: { $0.subject.id == subject.id }) {
            list.remove(at: idx)
            save(list, key: favoritesKey)
            return false
        } else {
            list.insert(AnimeFavoriteItem(subject: subject, addedAt: Date().timeIntervalSince1970), at: 0)
            save(list, key: favoritesKey)
            return true
        }
    }

    // MARK: - Watch History (观看历史)

    func history() -> [AnimeHistoryItem] {
        guard let raw = KVStore.shared.get(historyKey) as? String,
              let data = raw.data(using: .utf8),
              let items = try? JSONDecoder().decode([AnimeHistoryItem].self, from: data) else {
            return []
        }
        return items.sorted { $0.updatedAt > $1.updatedAt }
    }

    func historyItem(for subjectId: Int) -> AnimeHistoryItem? {
        history().first { $0.subject.id == subjectId }
    }

    func recordProgress(subject: AnimeSubject,
                        ruleName: String,
                        detailURL: String,
                        roadIndex: Int,
                        episodeIndex: Int,
                        episodeName: String,
                        positionSeconds: Double,
                        durationSeconds: Double) {
        var list = history()
        list.removeAll { $0.subject.id == subject.id }
        let entry = AnimeHistoryItem(
            subject: subject,
            ruleName: ruleName,
            detailURL: detailURL,
            roadIndex: roadIndex,
            episodeIndex: episodeIndex,
            episodeName: episodeName,
            positionSeconds: positionSeconds,
            durationSeconds: durationSeconds,
            updatedAt: Date().timeIntervalSince1970
        )
        list.insert(entry, at: 0)
        if list.count > maxHistory {
            list = Array(list.prefix(maxHistory))
        }
        save(list, key: historyKey)
    }

    func removeHistory(subjectId: Int) {
        var list = history()
        list.removeAll { $0.subject.id == subjectId }
        save(list, key: historyKey)
    }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value),
              let json = String(data: data, encoding: .utf8) else { return }
        KVStore.shared.set(key, json)
    }
}
