import XCTest
@testable import PartCutCore

final class ManualSplitTests: XCTestCase {
    func testSplitAtPlayheadMiddle() {
        let base = SplitEngine.splitByParts(durationMs: 10_000, parts: 1)
        let out = SplitEngine.splitAtPlayhead(base, atMs: 4_000)!
        XCTAssertEqual(out.segments.count, 2)
        XCTAssertEqual(out.segments[0].endMs, 4_000)
        XCTAssertEqual(out.segments[1].startMs, 4_000)
        XCTAssertEqual(out.segments[1].endMs, 10_000)
        XCTAssertEqual(out.selectedID, out.segments[1].id)
        XCTAssertNotEqual(out.segments[0].id, out.segments[1].id)
        XCTAssertTrue(SplitEngine.coversExactly(out.segments, durationMs: 10_000))
    }
    func testSplitKeepsFlagsOnBothHalves() {
        var base = SplitEngine.splitByParts(durationMs: 10_000, parts: 1)
        base[0].isMuted = true
        base[0].crop = Crop(kind: .square1x1)
        let out = SplitEngine.splitAtPlayhead(base, atMs: 5_000)!
        XCTAssertTrue(out.segments.allSatisfy { $0.isMuted && $0.crop?.kind == .square1x1 })
    }
    func testSplitAtEdgesRejected() {
        let base = SplitEngine.splitByParts(durationMs: 10_000, parts: 1)
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 0))
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 10_000))
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 50))
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 9_950))
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 20_000))
        XCTAssertNotNil(SplitEngine.splitAtPlayhead(base, atMs: 100))
    }
    func testSplitPicksSegmentUnderPlayhead() {
        let base = SplitEngine.splitByParts(durationMs: 30_000, parts: 3)
        let out = SplitEngine.splitAtPlayhead(base, atMs: 25_000)!
        XCTAssertEqual(out.segments.count, 4)
        XCTAssertEqual(out.segments.map { $0.startMs }, [0, 10_000, 20_000, 25_000])
        XCTAssertEqual(out.segments.map { $0.name }, ["Part 1", "Part 2", "Part 3", "Part 4"])
    }
    func testSplitOnBoundaryBetweenSegmentsRejected() {
        let base = SplitEngine.splitByParts(durationMs: 20_000, parts: 2)
        XCTAssertNil(SplitEngine.splitAtPlayhead(base, atMs: 10_000))
    }
    func testSplitPrefersSelectedWhenOverlapping() {
        let a = Segment(name: "A", startMs: 0, endMs: 10_000)
        let b = Segment(name: "B", startMs: 2_000, endMs: 8_000)
        let out = SplitEngine.splitAtPlayhead([a, b], atMs: 5_000, preferring: b.id)!
        XCTAssertEqual(out.segments.count, 3)
        XCTAssertEqual(out.segments[0].id, a.id)
        XCTAssertEqual(out.segments[1].endMs, 5_000)
    }
    func testCustomNameSplitGetsSuffix() {
        let seg = Segment(name: "Intro", startMs: 0, endMs: 10_000)
        let out = SplitEngine.splitAtPlayhead([seg], atMs: 5_000)!
        XCTAssertEqual(out.segments.map { $0.name }, ["Intro", "Intro (2)"])
    }
    func testAddSegmentClamped() {
        let out = SplitEngine.addSegment([], startMs: 58_000, lengthMs: 5_000, durationMs: 60_000)!
        XCTAssertEqual(out.segments[0].endMs, 60_000)
        XCTAssertEqual(out.segments[0].startMs, 55_000)
        let mid = SplitEngine.addSegment(out.segments, startMs: 10_000, lengthMs: 5_000, durationMs: 60_000)!
        XCTAssertEqual(mid.segments.count, 2)
        XCTAssertEqual(mid.segments[1].startMs, 10_000)
        XCTAssertEqual(mid.segments[1].endMs, 15_000)
        XCTAssertEqual(mid.segments[1].name, "Part 2")
    }
    func testAddSegmentShortVideo() {
        let out = SplitEngine.addSegment([], startMs: 0, lengthMs: 5_000, durationMs: 2_000)!
        XCTAssertEqual(out.segments[0].startMs, 0)
        XCTAssertEqual(out.segments[0].endMs, 2_000)
    }
    func testMoveRenumbersDefaultNames() {
        var s = SplitEngine.splitByParts(durationMs: 30_000, parts: 3)
        let id = s[2].id
        s = SplitEngine.move(s, id: id, by: -2)
        XCTAssertEqual(s[0].id, id)
        XCTAssertEqual(s.map { $0.name }, ["Part 1", "Part 2", "Part 3"])
        XCTAssertEqual(s[0].startMs, 20_000)
    }
    func testMoveClampsAtEnds() {
        let s = SplitEngine.splitByParts(durationMs: 30_000, parts: 3)
        XCTAssertEqual(SplitEngine.move(s, id: s[0].id, by: -1), s)
        XCTAssertEqual(SplitEngine.move(s, id: s[2].id, by: 5), s)
        XCTAssertEqual(SplitEngine.move(s, id: UUID(), by: 1), s)
    }
    func testDeleteRenumbers() {
        let s = SplitEngine.splitByParts(durationMs: 30_000, parts: 3)
        let out = SplitEngine.delete(s, id: s[1].id)
        XCTAssertEqual(out.map { $0.name }, ["Part 1", "Part 2"])
        XCTAssertEqual(out.map { $0.startMs }, [0, 20_000])
    }
    func testSortedByStartIsStable() {
        let a = Segment(name: "a", startMs: 5_000, endMs: 6_000)
        let b = Segment(name: "b", startMs: 1_000, endMs: 2_000)
        let c = Segment(name: "c", startMs: 5_000, endMs: 7_000)
        XCTAssertEqual(SplitEngine.sortedByStart([a, b, c]).map { $0.name }, ["b", "a", "c"])
    }
    func testMuteAll() {
        let s = SplitEngine.splitByParts(durationMs: 9_000, parts: 3)
        XCTAssertTrue(SplitEngine.setMuted(s, muted: true).allSatisfy { $0.isMuted })
        XCTAssertTrue(SplitEngine.setMuted(SplitEngine.setMuted(s, muted: true), muted: false).allSatisfy { !$0.isMuted })
    }
    func testNewSegmentsAreNotMutedByDefault() {
        XCTAssertTrue(SplitEngine.splitByParts(durationMs: 9_000, parts: 3).allSatisfy { !$0.isMuted && $0.isEnabled })
    }
    func testTotalDurationOnlyEnabled() {
        var s = SplitEngine.splitByParts(durationMs: 9_000, parts: 3)
        s[1].isEnabled = false
        XCTAssertEqual(SplitEngine.totalDurationMs(s), 9_000)
        XCTAssertEqual(SplitEngine.totalDurationMs(s, onlyEnabled: true), 6_000)
    }
    func testCoversExactlyDetectsGapAndOverlap() {
        let gap = [Segment(name: "a", startMs: 0, endMs: 4_000), Segment(name: "b", startMs: 5_000, endMs: 10_000)]
        let overlap = [Segment(name: "a", startMs: 0, endMs: 6_000), Segment(name: "b", startMs: 5_000, endMs: 10_000)]
        XCTAssertFalse(SplitEngine.coversExactly(gap, durationMs: 10_000))
        XCTAssertFalse(SplitEngine.coversExactly(overlap, durationMs: 10_000))
        XCTAssertFalse(SplitEngine.coversExactly([], durationMs: 10_000))
    }
    func testDefaultNameDetection() {
        XCTAssertTrue(SplitEngine.isDefaultName("Part 12"))
        XCTAssertFalse(SplitEngine.isDefaultName("Part"))
        XCTAssertFalse(SplitEngine.isDefaultName("Part x"))
        XCTAssertFalse(SplitEngine.isDefaultName("Intro"))
    }
}
