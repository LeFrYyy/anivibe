import Foundation
import UIKit
import WidgetKit
import AnivibeCore

/// Мост между приложением и виджетом.
///
/// Приложение пишет снимок «Продолжить просмотр» в общий App Group-файл и просит
/// WidgetKit перестроить таймлайн. Виджет только читает этот файл — сеть ему не нужна.
@MainActor
enum WidgetBridge {
    private static var current: WidgetSnapshot?
    private static var posterTask: Task<Void, Never>?
    /// Публикует текущее состояние библиотеки и обновляет виджеты.
    @discardableResult
    static func publish(continueWatching: [ContinueWatchingItem], libraryCount: Int) -> Bool {
        var snapshot = WidgetSnapshotStore.make(from: continueWatching, libraryCount: libraryCount)
        let previous = current ?? WidgetSnapshotStore.read()
        let item = snapshot.primaryItem
        let samePoster = item?.id == previous.primaryItem?.id && item?.coverURL == previous.primaryItem?.coverURL
        if samePoster, item != nil {
            snapshot.posterJPEG = previous.posterJPEG
        } else {
            posterTask?.cancel()
            posterTask = nil
        }

        // Playback saves every five seconds. Only reload for visible changes.
        if current == nil || !samePoster || item?.subtitle != previous.primaryItem?.subtitle ||
            item?.title != previous.primaryItem?.title || previous.libraryCount != libraryCount {
            guard WidgetSnapshotStore.write(snapshot) else { current = nil; return false }
            current = snapshot
            WidgetCenter.shared.reloadAllTimelines()
        }
        if let item, let url = item.coverURL, url.scheme == "https",
           snapshot.posterJPEG == nil, posterTask == nil {
            posterTask = Task {
                let data = await posterData(for: url)
                guard !Task.isCancelled else { return }
                posterTask = nil
                // A late download must never restore a previous title after a switch or logout.
                guard let data, var latest = current, latest.primaryItem?.id == item.id,
                      latest.primaryItem?.coverURL == url else { return }
                latest.posterJPEG = data
                guard WidgetSnapshotStore.write(latest) else { return }
                current = latest
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
        return true
    }

    nonisolated private static func posterData(for url: URL) async -> Data? {
        let size = ImageDecodeSize(width: 384, height: 576)
        guard let image = try? await ImagePipeline.shared.image(for: url, size: size),
              !Task.isCancelled, let jpeg = image.jpegData(compressionQuality: 0.8),
              jpeg.count <= 512 * 1024 else { return nil }
        return jpeg
    }
}
