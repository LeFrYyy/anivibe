import WidgetKit
import SwiftUI
import AnivibeCore

/// Одна точка входа таймлайна: снимок «Продолжить просмотр» из App Group.
struct ContinueWatchingEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    var hasSharedContainer = true
}

/// Провайдер таймлайна. Данные локальные, поэтому сеть не нужна:
/// таймлайн перестраивается при обновлении снимка приложением (`WidgetCenter.reloadAllTimelines`)
/// и раз в 30 минут как страховка.
struct ContinueWatchingProvider: TimelineProvider {
    private static let refreshInterval: TimeInterval = 30 * 60

    func placeholder(in context: Context) -> ContinueWatchingEntry {
        ContinueWatchingEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (ContinueWatchingEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueWatchingEntry>) -> Void) {
        let now = Date()
        let entry = currentEntry(at: now)
        let next = now.addingTimeInterval(Self.refreshInterval)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func currentEntry(at date: Date) -> ContinueWatchingEntry {
        guard WidgetSnapshotStore.directory() != nil else {
            return ContinueWatchingEntry(date: date, snapshot: .empty, hasSharedContainer: false)
        }
        return ContinueWatchingEntry(date: date, snapshot: WidgetSnapshotStore.read())
    }
}

extension WidgetSnapshot {
    /// Демонстрационные данные для галереи виджетов и превью — без реальной библиотеки.
    static var preview: WidgetSnapshot {
        WidgetSnapshot(continueWatching: [
            Item(id: 16498, title: "Атака титанов", episode: 5, progress: 0.62)
        ], libraryCount: 12, updatedAt: Date())
    }
}
