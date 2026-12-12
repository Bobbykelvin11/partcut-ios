import XCTest
@testable import PartCutCore

final class SplitByIntervalTests: XCTestCase {
    func testExactMultiple() {
        let s = SplitEngine.splitByInterval(durationMs: 60_000, intervalMs: 15_000, remainder: .keep)
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.map { $0.startMs }, [0, 15_000, 30_000, 45_000])
        XCTAssertEqual(s.last?.endMs, 60_000)
    }
    func testKeepShortRemainder() {
        let s = SplitEngine.splitByInterval(durationMs: 100_000, intervalMs: 30_000, remainder: .keep)
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.last?.durationMs, 10_000)
        XCTAssertTrue(SplitEngine.coversExactly(s, durationMs: 100_000))
    }
    func testMergeShortRemainderIntoPrevious() {
        let s = SplitEngine.splitByInterval(durationMs: 100_000, intervalMs: 30_000, remainder: .merge)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.last?.startMs, 60_000)
        XCTAssertEqual(s.last?.endMs, 100_000)
        XCTAssertTrue(SplitEngine.coversExactly(s, durationMs: 100_000))
    }
    func testMergeKeepsLongRemainder() {
        let s = SplitEngine.splitByInterval(durationMs: 110_000, intervalMs: 30_000, remainder: .merge)
        XCTAssertEqual(s.count, 4)
        XCTAssertEqual(s.last?.durationMs, 20_000)
    }
    func testMergeBoundaryExactlyHalfIsKept() {
        let s = SplitEngine.splitByInterval(durationMs: 75_000, intervalMs: 30_000, remainder: .merge)
        XCTAssertEqual(s.count, 3)
        XCTAssertEqual(s.last?.durationMs, 15_000)
    }
    func testMergeNeverEatsOnlySegment() {
        let s = SplitEngine.splitByInterval(durationMs: 4_000, intervalMs: 30_000, remainder: .merge)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?.durationMs, 4_000)
    }
    func testIntervalLongerThanVideo() {
        let s = SplitEngine.splitByInterval(durationMs: 20_000, intervalMs: 60_000, remainder: .keep)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].endMs, 20_000)
    }
    func testPresetsCoverVideo() {
        for interval in [15_000, 30_000, 60_000, 90_000, 180_000] {
            for policy in RemainderPolicy.allCases {
                let s = SplitEngine.splitByInterval(durationMs: 745_321, intervalMs: interval, remainder: policy)
                XCTAssertTrue(SplitEngine.coversExactly(s, durationMs: 745_321), "\(interval) \(policy)")
            }
        }
    }
    func testRangeLimited() {
        let s = SplitEngine.splitByInterval(durationMs: 100_000, intervalMs: 10_000, remainder: .keep, rangeStartMs: 20_000, rangeEndMs: 45_000)
        XCTAssertEqual(s.first?.startMs, 20_000)
        XCTAssertEqual(s.last?.endMs, 45_000)
        XCTAssertEqual(s.count, 3)
    }
    func testInvalidInputs() {
        XCTAssertTrue(SplitEngine.splitByInterval(durationMs: 0, intervalMs: 1000, remainder: .keep).isEmpty)
        XCTAssertTrue(SplitEngine.splitByInterval(durationMs: 1000, intervalMs: 0, remainder: .keep).isEmpty)
        XCTAssertTrue(SplitEngine.splitByInterval(durationMs: 1000, intervalMs: -5, remainder: .keep).isEmpty)
    }
    func testSegmentCountCapped() {
        let s = SplitEngine.splitByInterval(durationMs: 100_000_000, intervalMs: 1_000, remainder: .keep)
        XCTAssertEqual(s.count, SplitEngine.maxSegments)
    }
    func testNamesSequential() {
        let s = SplitEngine.splitByInterval(durationMs: 45_000, intervalMs: 15_000, remainder: .keep)
        XCTAssertEqual(s.map { $0.name }, ["Part 1", "Part 2", "Part 3"])
    }
}
