import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Синхронизация библиотеки через Supabase PostgREST (/rest/v1).
/// Таблицы и политики RLS — в `supabase/migrations`.
/// Правило конфликтов: побеждает запись с более поздним `updated_at`.
public actor SupabaseSyncService {
    public struct Report: Equatable, Sendable {
        public let pushed: Int
        public let pulled: Int
        public let finishedAt: Date
    }

    public struct RESTError: Error, Equatable, Sendable {
        public let table: String
        public let isWrite: Bool
        public let underlying: APIError
        public let code: String?

        public var userMessage: String {
            let action = isWrite ? "записи" : "чтения"
            let detail: String
            switch code {
            case "PGRST205", "42P01": detail = "Таблица недоступна через API Supabase."
            case "PGRST204", "42703", "42P10": detail = "Схема таблицы отличается от ожидаемой."
            case "23514": detail = "Одна из записей не прошла проверку базы данных."
            default: detail = underlying.userMessage
            }
            let suffix = code.map { " Код \($0)." } ?? ""
            return "Ошибка \(action) \(table). \(detail)\(suffix)"
        }
    }

    private struct ErrorCode: Decodable { let code: String? }

    private let config: AppConfiguration.Supabase
    private let transport: HTTPTransport
    private let auth: SupabaseAuthClient
    private let library: LibraryRepository
    private let now: @Sendable () -> Date
    private var isRunning = false

    public init(config: AppConfiguration.Supabase, transport: HTTPTransport, auth: SupabaseAuthClient,
                library: LibraryRepository, now: @escaping @Sendable () -> Date = { Date() }) {
        self.config = config
        self.transport = transport
        self.auth = auth
        self.library = library
        self.now = now
    }

    public func sync() async throws -> Report {
        guard !isRunning else { throw APIError.badRequest("Синхронизация уже выполняется") }
        isRunning = true
        defer { isRunning = false }

        let session = try await auth.validSession()
        let startedAt = now()
        let userID = session.user.id
        guard let changes = await library.syncBatch(for: userID) else { throw AuthError.notSignedIn }
        let since = changes.since

        // 1. Отправляем локальные изменения.
        if !changes.entries.isEmpty {
            try await upsert(table: "library_entries", conflict: "user_id,anime_id",
                             rows: changes.entries.map { EntryRow(entry: $0, userID: userID) }, token: session.accessToken)
        }
        if !changes.progress.isEmpty {
            try await upsert(table: "watch_progress", conflict: "user_id,anime_id,episode,source_key",
                             rows: changes.progress.map { ProgressRow(progress: $0, userID: userID) }, token: session.accessToken)
        }
        if !changes.history.isEmpty {
            try await upsert(table: "watch_history", conflict: "id",
                             rows: changes.history.map { HistoryRow(item: $0, userID: userID) }, token: session.accessToken)
        }

        // 2. Забираем изменения с сервера (с небольшим перекрытием на расхождение часов).
        let pullSince = since?.addingTimeInterval(-120)
        let entries: [EntryRow] = try await fetch(table: "library_entries", timeColumn: "updated_at", since: pullSince, token: session.accessToken)
        let progress: [ProgressRow] = try await fetch(table: "watch_progress", timeColumn: "updated_at", since: pullSince, token: session.accessToken)
        let history: [HistoryRow] = try await fetch(table: "watch_history", timeColumn: "updated_at", since: pullSince, token: session.accessToken)

        guard await library.applySync(entries: entries.map(\.model), progress: progress.map(\.model), history: history.map(\.model),
                                      accountID: userID, startedAt: startedAt) else { throw APIError.badRequest("Аккаунт сменился или библиотека не сохранилась. Повторите синхронизацию.") }
        return Report(pushed: changes.entries.count + changes.progress.count + changes.history.count,
                      pulled: entries.count + progress.count + history.count, finishedAt: now())
    }

    /// Called in the same SessionStore sync cycle as library. RLS stays own-only.
    public func syncCollections(_ records: [CollectionSyncRecord], expectedUserID: String) async throws -> [CollectionSyncRecord] {
        let session = try await auth.validSession()
        guard session.user.id == expectedUserID else { throw AuthError.notSignedIn }
        if !records.isEmpty {
            try await upsert(table: "account_collections", conflict: "user_id,id",
                             rows: records.map { CollectionRow(record: $0, userID: expectedUserID) }, token: session.accessToken)
        }
        let rows: [CollectionRow] = try await fetch(table: "account_collections", timeColumn: "updated_at", since: nil, token: session.accessToken)
        guard (try await auth.validSession()).user.id == expectedUserID else { throw AuthError.notSignedIn }
        return rows.filter { $0.user_id == expectedUserID }.map(\.model)
    }

    public func syncTierList(_ local: TierListSet?, expectedUserID: String) async throws -> TierListSet? {
        let session = try await auth.validSession()
        guard session.user.id == expectedUserID else { throw AuthError.notSignedIn }
        if let local {
            try await upsert(table: "tier_lists", conflict: "user_id",
                             rows: [TierListRow(tierList: local, userID: expectedUserID)], token: session.accessToken)
        }
        let rows: [TierListRow] = try await fetch(table: "tier_lists", timeColumn: "updated_at", since: nil, token: session.accessToken)
        guard (try await auth.validSession()).user.id == expectedUserID else { throw AuthError.notSignedIn }
        return rows.first(where: { $0.user_id == expectedUserID })?.data
    }

    // MARK: - REST

    private func upsert<Row: Encodable>(table: String, conflict: String, rows: [Row], token: String) async throws {
        let chunkSize = (table == "account_collections" || table == "tier_lists") ? 1 : 200
        for chunk in stride(from: 0, to: rows.count, by: chunkSize).map({ Array(rows[$0..<min($0 + chunkSize, rows.count)]) }) {
            var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
            comps.queryItems = [URLQueryItem(name: "on_conflict", value: conflict)]
            let request = URLRequest.json(url: comps.url!, body: try Self.encoder.encode(chunk), headers: [
                "apikey": config.anonKey,
                "Authorization": "Bearer \(token)",
                "Prefer": "resolution=merge-duplicates,return=minimal"
            ])
            let (data, response) = try await transport.send(request)
            try Self.validate(response, data: data, table: table, isWrite: true)
        }
    }

    private func fetch<Row: Decodable>(table: String, timeColumn: String, since: Date?, token: String) async throws -> [Row] {
        var output: [Row] = []
        var offset = 0
        let tieBreaker: String
        switch table {
        case "watch_history", "account_collections": tieBreaker = "id.asc"
        case "tier_lists": tieBreaker = "user_id.asc"
        case "watch_progress": tieBreaker = "anime_id.asc,episode.asc,source_key.asc"
        default: tieBreaker = "anime_id.asc"
        }
        while true {
            try Task.checkCancellation()
            var comps = URLComponents(url: config.url.appendingPathComponent("rest/v1/\(table)"), resolvingAgainstBaseURL: false)!
            var items = [URLQueryItem(name: "select", value: "*"), URLQueryItem(name: "order", value: "\(timeColumn).asc,\(tieBreaker)"),
                         URLQueryItem(name: "limit", value: "500"), URLQueryItem(name: "offset", value: String(offset))]
            if let since { items.append(URLQueryItem(name: timeColumn, value: "gt.\(Self.iso.string(from: since))")) }
            comps.queryItems = items
            comps.percentEncodedQuery = comps.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            let request = URLRequest.json(url: comps.url!, method: "GET", body: nil, headers: [
                "apikey": config.anonKey, "Authorization": "Bearer \(token)"
            ])
            let (data, response) = try await transport.send(request)
            try Self.validate(response, data: data, table: table, isWrite: false)
            let rows: [Row]
            do { rows = try Self.decoder.decode([Row].self, from: data) }
            catch { throw APIError.decoding(String(describing: error)) }
            output += rows
            if rows.count < 500 { return output }
            offset += rows.count
        }
    }

    private static func validate(_ response: HTTPURLResponse, data: Data, table: String, isWrite: Bool) throws {
        guard let error = APIError.from(status: response.statusCode, data: data, headers: response) else { return }
        let code = (try? JSONDecoder().decode(ErrorCode.self, from: data))?.code
        let safeCode = code.flatMap { value in
            value.range(of: #"^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$"#, options: .regularExpression) == nil ? nil : value
        }
        throw RESTError(table: table, isWrite: isWrite, underlying: error, code: safeCode)
    }

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, enc in
            var c = enc.singleValueContainer()
            try c.encode(iso.string(from: date))
        }
        return e
    }

    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let d = iso.date(from: s) { return d }
            let plain = ISO8601DateFormatter()
            if let d = plain.date(from: s) { return d }
            // Postgres может вернуть «2026-10-11T10:00:00.123456+00:00» — обрезаем микросекунды.
            if let r = s.range(of: #"\.\d+"#, options: .regularExpression) {
                var t = s
                let frac = String(s[r].prefix(4))
                t.replaceSubrange(r, with: frac)
                if let d = iso.date(from: t) { return d }
            }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }
}

// MARK: - Row DTOs (snake_case = колонки таблиц)

struct EntryRow: Codable {
    let user_id: String
    let anime_id: Int
    let title: String
    let cover_url: String?
    let episode_count: Int?
    let status: String?
    let is_favorite: Bool
    let last_episode: Int?
    let is_deleted: Bool
    let updated_at: Date

    init(entry: LibraryEntry, userID: String) {
        user_id = userID
        anime_id = entry.anime.id
        title = entry.anime.title
        cover_url = entry.anime.coverURL?.absoluteString
        episode_count = entry.anime.episodeCount
        status = entry.status?.rawValue
        is_favorite = entry.isFavorite
        last_episode = entry.lastEpisode
        is_deleted = entry.isDeleted
        updated_at = entry.updatedAt
    }

    // Bulk upserts require the same keys on every row. Explicit nulls also clear
    // the corresponding columns when an existing row is updated.
    private enum CodingKeys: String, CodingKey {
        case user_id, anime_id, title, cover_url, episode_count, status, is_favorite, last_episode, is_deleted, updated_at
    }

    func encode(to encoder: Encoder) throws {
        var row = encoder.container(keyedBy: CodingKeys.self)
        try row.encode(user_id, forKey: .user_id)
        try row.encode(anime_id, forKey: .anime_id)
        try row.encode(title, forKey: .title)
        try row.encode(cover_url, forKey: .cover_url)
        try row.encode(episode_count, forKey: .episode_count)
        try row.encode(status, forKey: .status)
        try row.encode(is_favorite, forKey: .is_favorite)
        try row.encode(last_episode, forKey: .last_episode)
        try row.encode(is_deleted, forKey: .is_deleted)
        try row.encode(updated_at, forKey: .updated_at)
    }

    var model: LibraryEntry {
        LibraryEntry(anime: AnimeSnapshot(id: anime_id, title: title, coverURL: cover_url.flatMap(URL.init(string:)), episodeCount: episode_count),
                     status: status.flatMap(LibraryStatus.init(rawValue:)), isFavorite: is_favorite,
                     lastEpisode: last_episode, updatedAt: updated_at, isDeleted: is_deleted)
    }
}

struct ProgressRow: Codable {
    let source_key: String?
    let user_id: String
    let anime_id: Int
    let episode: Int
    let position_seconds: Double
    let duration_seconds: Double
    let updated_at: Date

    init(progress: WatchProgress, userID: String) {
        user_id = userID
        source_key = progress.sourceKey ?? ""
        anime_id = progress.animeId
        episode = progress.episode
        position_seconds = progress.position
        duration_seconds = progress.duration
        updated_at = progress.updatedAt
    }

    var model: WatchProgress {
        WatchProgress(animeId: anime_id, episode: episode, position: position_seconds, duration: duration_seconds, updatedAt: updated_at, sourceKey: source_key?.nilIfBlank)
    }
}

struct HistoryRow: Codable {
    let deleted_at: Date?
    let updated_at: Date?
    let source_key: String?
    let id: UUID
    let user_id: String
    let anime_id: Int
    let title: String
    let cover_url: String?
    let episode: Int
    let watched_at: Date

    init(item: HistoryItem, userID: String) {
        deleted_at = item.deletedAt
        updated_at = item.syncTimestamp
        source_key = item.sourceKey ?? ""
        id = item.id
        user_id = userID
        anime_id = item.anime.id
        title = item.anime.title
        cover_url = item.anime.coverURL?.absoluteString
        episode = item.episode
        watched_at = item.watchedAt
    }

    private enum CodingKeys: String, CodingKey {
        case deleted_at, updated_at, source_key, id, user_id, anime_id, title, cover_url, episode, watched_at
    }

    func encode(to encoder: Encoder) throws {
        var row = encoder.container(keyedBy: CodingKeys.self)
        try row.encode(deleted_at, forKey: .deleted_at)
        try row.encode(updated_at, forKey: .updated_at)
        try row.encode(source_key, forKey: .source_key)
        try row.encode(id, forKey: .id)
        try row.encode(user_id, forKey: .user_id)
        try row.encode(anime_id, forKey: .anime_id)
        try row.encode(title, forKey: .title)
        try row.encode(cover_url, forKey: .cover_url)
        try row.encode(episode, forKey: .episode)
        try row.encode(watched_at, forKey: .watched_at)
    }

    var model: HistoryItem {
        HistoryItem(id: id, anime: AnimeSnapshot(id: anime_id, title: title, coverURL: cover_url.flatMap(URL.init(string:))),
                    episode: episode, watchedAt: watched_at, sourceKey: source_key?.nilIfBlank, deletedAt: deleted_at)
    }
}

struct CollectionRow: Codable {
    let user_id: String
    let id: UUID
    let folder: AnimeCollection
    let sort_order: Int
    let updated_at: Date
    let mutation_id: UUID
    let is_deleted: Bool
    init(record: CollectionSyncRecord, userID: String) {
        user_id = userID; id = record.id; folder = record.folder; sort_order = record.rank
        updated_at = record.updatedAt; mutation_id = record.mutationID; is_deleted = record.isDeleted
    }
    var model: CollectionSyncRecord {
        CollectionSyncRecord(folder: folder, rank: sort_order, updatedAt: updated_at, mutationID: mutation_id, isDeleted: is_deleted)
    }
}

struct TierListRow: Codable {
    let user_id: String
    let visibility: String
    let data: TierListSet
    let updated_at: Date
    let mutation_id: UUID

    init(tierList: TierListSet, userID: String) {
        user_id = userID
        // Столбец отражает «есть ли публичные списки» — фактическая фильтрация идёт поэлементно в RPC.
        visibility = tierList.lists.contains { $0.list.visibility == .publicList } ? "public" : "private"
        data = tierList
        updated_at = tierList.updatedAt
        mutation_id = tierList.mutationID
    }
}
