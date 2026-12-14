import Foundation

/// Данные, которыми приложение делится с виджетом через App Group.
///
/// Модель намеренно платформенно-независима (только Foundation), чтобы её мог читать
/// и тестировать `AnivibeCore`, а виджет — просто декодировать из общего файла.
/// Никаких секретов и токенов здесь нет: только название, постер и прогресс.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    /// Один тайтл для отображения в виджете.
    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public enum EpisodeState: String, Codable, Hashable, Sendable {
            case next, finished
        }
        /// ID тайтла AniList — из него строится deep link `anivibe://anime/<id>`.
        public let id: Int
        public let title: String
        public let coverURL: URL?
        public let episode: Int
        public let progress: Double
        public let episodeState: EpisodeState?

        public init(id: Int, title: String, coverURL: URL? = nil, episode: Int, progress: Double,
                    episodeState: EpisodeState? = nil) {
            self.id = id
            self.title = title
            self.coverURL = coverURL
            self.episode = episode
            self.progress = progress.isFinite ? min(1, max(0, progress)) : 0
            self.episodeState = episodeState
        }

        /// Прогресс, безопасный для отрисовки (0…1, конечное число).
        public var safeProgress: Double {
            guard progress.isFinite else { return 0 }
            return min(1, max(0, progress))
        }

        public var percent: Int { Int(safeProgress * 100) }

        public var subtitle: String {
            switch episodeState {
            case .next: return "Далее · серия \(episode)"
            case .finished: return "Серия \(episode) просмотрена"
            case nil: return "Серия \(episode) · \(percent)%"
            }
        }
    }

    public var version: Int
    /// Тайтлы «Продолжить просмотр», от новых к старым.
    public var continueWatching: [Item]
    /// Сколько тайтлов в библиотеке со статусом (для бейджа).
    public var libraryCount: Int
    public var updatedAt: Date
    /// Small offline copy of the primary item's cover, written atomically with the title.
    public var posterJPEG: Data?

    public init(version: Int = WidgetSnapshot.currentVersion, continueWatching: [Item] = [],
                libraryCount: Int = 0, updatedAt: Date = Date()) {
        self.version = version
        self.continueWatching = continueWatching
        self.libraryCount = libraryCount
        self.updatedAt = updatedAt
    }

    public static let empty = WidgetSnapshot()

    /// Все размеры виджета совпадают с первой карточкой на главной.
    public var primaryItem: Item? { continueWatching.first }

    /// deep link для тайтла: `anivibe://anime/<id>`.
    public static func deepLink(for animeID: Int) -> URL? {
        URL(string: "anivibe://anime/\(animeID)")
    }

    /// Разбор deep link виджета. `nil`, если это не ссылка на тайтл.
    public static func animeID(from url: URL) -> Int? {
        guard url.scheme == "anivibe", url.host == "anime" else { return nil }
        let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !id.isEmpty, let value = Int(id), value > 0 else { return nil }
        return value
    }
}

/// Общий файл обмена между приложением и виджетом (App Group).
public enum WidgetSnapshotStore {
    /// Идентификатор App Group. Должен совпадать в обоих таргетах.
    public static let appGroupIdentifier = Bundle.main.object(forInfoDictionaryKey: "AnivibeAppGroup") as? String
        ?? "group.com.example.anivibe"
    public static let filename = "widget-snapshot.json"

    /// Каталог App Group. `nil`, если App Group не настроен (например, в тестах).
    public static func directory(fileManager: FileManager = .default) -> URL? {
        let bundle = Bundle.main
        let host = bundle.bundleURL.pathExtension == "appex"
            ? Bundle(url: bundle.bundleURL.deletingLastPathComponent().deletingLastPathComponent()) ?? bundle
            : bundle
        let groups = host.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for id in groupCandidates(base: appGroupIdentifier, hostID: host.bundleIdentifier, installerGroups: groups) {
            if let url = fileManager.containerURL(forSecurityApplicationGroupIdentifier: id) { return url }
        }
        return nil
    }

    // Some installers append the signing team to both the app ID and the group ID.
    // Only try variants of our own group. iOS still checks the signed entitlement.
    static func groupCandidates(base: String, hostID: String?, installerGroups: [String]) -> [String] {
        var groups = installerGroups.filter { $0 == base || $0.hasPrefix(base + ".") }
        if let hostID, ("group." + hostID).hasPrefix(base + "."), !groups.contains("group." + hostID) {
            groups.append("group." + hostID)
        }
        if !groups.contains(base) { groups.append(base) }
        return groups
    }

    public static func fileURL(fileManager: FileManager = .default) -> URL? {
        directory(fileManager: fileManager)?.appendingPathComponent(filename)
    }

    /// Сохраняет снимок в общий контейнер. Молча ничего не делает без App Group.
    @discardableResult
    public static func write(_ snapshot: WidgetSnapshot, fileManager: FileManager = .default) -> Bool {
        guard let url = fileURL(fileManager: fileManager) else { return false }
        do {
            let data = try encoder.encode(snapshot)
            try data.write(to: url, options: [.atomic])
            return true
        } catch {
            return false
        }
    }

    /// Читает снимок; при отсутствии/повреждении файла возвращает `.empty`.
    public static func read(fileManager: FileManager = .default) -> WidgetSnapshot {
        guard let url = fileURL(fileManager: fileManager),
              let data = try? Data(contentsOf: url),
              let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snapshot
    }

    public static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }

    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    /// Строит снимок из текущего состояния библиотеки (вызывается приложением).
    public static func make(from items: [ContinueWatchingItem], libraryCount: Int, now: Date = Date()) -> WidgetSnapshot {
        // `Item` вложен в `WidgetSnapshot`, а мы находимся в `WidgetSnapshotStore` —
        // здесь нужен полный квалификатор, иначе «cannot find 'Item' in scope».
        let mapped: [WidgetSnapshot.Item] = items.prefix(1).map { item in
            WidgetSnapshot.Item(id: item.anime.id, title: item.anime.title, coverURL: item.anime.coverURL,
                                episode: item.resume.episode, progress: item.resume.fraction,
                                episodeState: item.resume.isFinishedSourceEpisode ? .finished :
                                    (item.resume.isNextEpisode ? .next : nil))
        }
        return WidgetSnapshot(continueWatching: mapped, libraryCount: libraryCount, updatedAt: now)
    }
}
