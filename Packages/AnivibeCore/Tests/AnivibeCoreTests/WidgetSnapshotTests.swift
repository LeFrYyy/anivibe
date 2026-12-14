import Foundation
import XCTest
@testable import AnivibeCore

final class WidgetSnapshotTests: XCTestCase {
    func testDeepLinkRoundTrip() {
        let url = WidgetSnapshot.deepLink(for: 16498)
        XCTAssertEqual(url?.absoluteString, "anivibe://anime/16498")
        XCTAssertEqual(WidgetSnapshot.animeID(from: url!), 16498)
    }

    func testDeepLinkRejectsForeignAndMalformedURLs() {
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "https://example.com/anime/1")!))
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "anivibe://auth/callback")!))
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "anivibe://anime/")!))
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "anivibe://anime/abc")!))
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "anivibe://anime/-5")!))
        XCTAssertNil(WidgetSnapshot.animeID(from: URL(string: "anivibe://anime/0")!))
    }

    func testProgressIsClampedAndFinite() {
        let item = WidgetSnapshot.Item(id: 1, title: "A", episode: 3, progress: 5)
        XCTAssertEqual(item.safeProgress, 1)
        XCTAssertEqual(item.percent, 100)
        let negative = WidgetSnapshot.Item(id: 1, title: "A", episode: 1, progress: -1)
        XCTAssertEqual(negative.safeProgress, 0)
        let nan = WidgetSnapshot.Item(id: 1, title: "A", episode: 1, progress: .nan)
        XCTAssertEqual(nan.safeProgress, 0)
    }

    func testSnapshotEncodesAndDecodesWithoutGroup() throws {
        var snapshot = WidgetSnapshot(continueWatching: [
            WidgetSnapshot.Item(id: 7, title: "Frieren", coverURL: URL(string: "https://x/c.jpg"), episode: 2, progress: 0.4)
        ], libraryCount: 12, updatedAt: Date(timeIntervalSince1970: 1_800_000_000))

        snapshot.posterJPEG = Data([1, 2, 3])
        let data = try WidgetSnapshotStore.encoder.encode(snapshot)
        let decoded = try WidgetSnapshotStore.decoder.decode(WidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.primaryItem?.id, 7)
        XCTAssertEqual(decoded.version, WidgetSnapshot.currentVersion)
    }

    func testWidgetTracksFirstVisibleHomeCardAfterNewProgressAndRemoval() async {
        let repo = LibraryRepository(persistence: InMemoryLibraryPersistence())
        let first = AnimeSnapshot(id: 1, title: "One", episodeCount: 12)
        let second = AnimeSnapshot(id: 2, title: "Two", episodeCount: 10)
        let now = Date()
        await repo.recordProgress(anime: first, episode: 2, position: 30, duration: 100,
                                  recordedAt: now.addingTimeInterval(-60))
        await repo.recordProgress(anime: second, episode: 3, position: 100, duration: 100, recordedAt: now)
        let home = await repo.viewState()
        let widget = WidgetSnapshotStore.make(from: home.continueWatching, libraryCount: 2)
        XCTAssertEqual(widget.continueWatching.map(\.id), [2])
        XCTAssertEqual(widget.primaryItem?.id, home.continueWatching.first?.id)
        XCTAssertEqual(widget.primaryItem?.episode, 4)
        XCTAssertEqual(widget.primaryItem?.episodeState, .next)
        await repo.setStatus(.dropped, for: second)
        let remaining = await repo.continueWatching()
        let updated = WidgetSnapshotStore.make(from: remaining, libraryCount: 2)
        XCTAssertEqual(updated.primaryItem?.id, 1)
        XCTAssertEqual(updated.primaryItem?.subtitle, "Серия 2 · 30%")
        await repo.remove(animeId: 1)
        let empty = await repo.continueWatching()
        XCTAssertNil(WidgetSnapshotStore.make(from: empty, libraryCount: 1).primaryItem)
    }

    func testGroupResolutionAllowsTeamSuffixAndRejectsUnrelatedApps() {
        let group = "group.com.example.anivibe"
        let team = group + ".ABCD123456"
        XCTAssertEqual(WidgetSnapshotStore.groupCandidates(base: group, hostID: "com.example.anivibe.ABCD123456",
                                                          installerGroups: ["group.other"]), [team, group])
        XCTAssertEqual(WidgetSnapshotStore.groupCandidates(base: group, hostID: nil,
                                                          installerGroups: [team, "group.com.example.anivibe2"]), [team, group])
        XCTAssertEqual(WidgetSnapshotStore.groupCandidates(base: group, hostID: "com.example.anivibe",
                                                          installerGroups: []), [group])
    }

    func testReadFallsBackToEmptyWhenFileMissing() {
        // В тестах App Group недоступен — read обязан вернуть пустой снимок, а не упасть.
        let snapshot = WidgetSnapshotStore.read()
        XCTAssertEqual(snapshot, .empty)
    }
}
