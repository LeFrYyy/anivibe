import XCTest
@testable import AnivibeCore

final class PlaybackJumpTests: XCTestCase {
    func testOpeningIsRelativeToCurrentPosition() {
        XCTAssertEqual(PlaybackJump.opening.target(from: 47.5, duration: 1400), 137.5)
        XCTAssertEqual(PlaybackJump.opening.target(from: 1390, duration: 1400), 1400)
    }

    func testDoubleTapOnEachSideAndRepeatedSeeks() throws {
        let left = PlaybackJump.doubleTap(onLeft: true)
        let right = PlaybackJump.doubleTap(onLeft: false)
        XCTAssertEqual(left.target(from: 25, duration: 60), 15)
        let first = try XCTUnwrap(right.target(from: 25, duration: 60))
        XCTAssertEqual(first, 35)
        XCTAssertEqual(right.target(from: first, duration: 60), 45)
    }

    func testEpisodeBoundariesAndUnloadedDuration() {
        XCTAssertEqual(PlaybackJump.backward.target(from: 4, duration: 60), 0)
        XCTAssertEqual(PlaybackJump.forward.target(from: 54, duration: 60), 60)
        XCTAssertEqual(PlaybackJump.forward.target(from: 54, duration: 0), 64)
        XCTAssertNil(PlaybackJump.opening.target(from: .nan, duration: 0))
    }
}
