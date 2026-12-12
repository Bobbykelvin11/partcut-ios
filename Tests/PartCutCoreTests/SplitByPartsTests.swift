import XCTest
@testable import PartCutCore

final class SplitByPartsTests: XCTestCase {
    func testTwoPartsEven() {
        let s = SplitEngine.splitByParts(durationMs: 10_000, parts: 2)
        XCTAssertEqual(s.map { $0.startMs }, [0, 5_000])
        XCTAssertEqual(s.map { $0.endMs }, [5_000, 10_000])
    }
    func testUnevenDurationNoGapsNoOverlaps() {
        for (dur, n) in [(10_001, 3), (59_999, 7), (1_000_003, 100), (12_345, 2), (100, 100), (99_999_999, 13)] {
            let s = SplitEngine.splitByParts(durationMs: dur, parts: n)
            XCTAssertEqual(s.count, n)
            XCTAssertEqual(s.first?.startMs, 0)
            XCTAssertEqual(s.last?.endMs, dur)
            for i in 1..<s.count { XCTAssertEqual(s[i].startMs, s[i - 1].endMs, "gap/overlap at \(i) for \(dur)/\(n)") }
            XCTAssertTrue(s.allSatisfy { $0.durationMs > 0 })
            XCTAssertEqual(s.reduce(0) { $0 + $1.durationMs }, dur)
            XCTAssertTrue(SplitEngine.coversExactly(s, durationMs: dur))
        }
    }
    func testLengthsDifferByAtMostOneMs() {
        let s = SplitEngine.splitByParts(durationMs: 100_001, parts: 7)
        let lens = s.map { $0.durationMs }
        XCTAssertLessThanOrEqual(lens.max()! - lens.min()!, 1)
    }
    func testNames() {
        let s = SplitEngine.splitByParts(durationMs: 9_000, parts: 3)
        XCTAssertEqual(s.map { $0.name }, ["Part 1", "Part 2", "Part 3"])
    }
    func testPartsClampedToMax() {
        XCTAssertEqual(SplitEngine.splitByParts(durationMs: 1_000_000, parts: 500).count, SplitEngine.maxParts)
    }
    func testPartsClampedToDuration() {
        let s = SplitEngine.splitByParts(durationMs: 5, parts: 50)
        XCTAssertEqual(s.count, 5)
        XCTAssertTrue(s.allSatisfy { $0.durationMs == 1 })
    }
    func testOnePartAndZeroParts() {
        XCTAssertEqual(SplitEngine.splitByParts(durationMs: 4_000, parts: 1).count, 1)
        XCTAssertEqual(SplitEngine.splitByParts(durationMs: 4_000, parts: 0).count, 1)
        XCTAssertEqual(SplitEngine.splitByParts(durationMs: 4_000, parts: -3).count, 1)
    }
    func testEmptyForZeroDuration() { XCTAssertTrue(SplitEngine.splitByParts(durationMs: 0, parts: 3).isEmpty) }
    func testHugeDurationNoOverflow() {
        let dur = Int(Int32.max)
        let s = SplitEngine.splitByParts(durationMs: dur, parts: 100)
        XCTAssertEqual(s.last?.endMs, dur)
        XCTAssertTrue(SplitEngine.coversExactly(s, durationMs: dur))
    }
}
