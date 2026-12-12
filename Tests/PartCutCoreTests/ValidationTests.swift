import XCTest
@testable import PartCutCore

final class ValidationTests: XCTestCase {
    let dur = 60_000

    func testValidSegmentHasNoIssues() { XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: 0, endMs: 60_000), durationMs: dur).isEmpty) }
    func testIssues() {
        XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: -1, endMs: 10), durationMs: dur).contains(.startNegative))
        XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: 0, endMs: 60_001), durationMs: dur).contains(.endBeyondDuration))
        XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: 500, endMs: 500), durationMs: dur).contains(.startNotBeforeEnd))
        XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: 900, endMs: 100), durationMs: dur).contains(.startNotBeforeEnd))
        XCTAssertTrue(SegmentRules.issues(for: Segment(name: "a", startMs: 0, endMs: 50), durationMs: dur).contains(.tooShort))
    }
    func testClampInsideVideo() {
        let c = SegmentRules.clamp(Segment(name: "a", startMs: -5_000, endMs: 90_000), durationMs: dur)
        XCTAssertEqual(c.startMs, 0); XCTAssertEqual(c.endMs, dur)
    }
    func testClampInvertedRange() {
        let c = SegmentRules.clamp(Segment(name: "a", startMs: 30_000, endMs: 10_000), durationMs: dur)
        XCTAssertTrue(SegmentRules.issues(for: c, durationMs: dur).isEmpty)
        XCTAssertEqual(c.startMs, 30_000)
        XCTAssertEqual(c.durationMs, SegmentRules.minLengthMs)
    }
    func testClampNearEnd() {
        let c = SegmentRules.clamp(Segment(name: "a", startMs: 59_990, endMs: 60_000), durationMs: dur)
        XCTAssertTrue(SegmentRules.issues(for: c, durationMs: dur).isEmpty)
        XCTAssertEqual(c.endMs, dur)
    }
    func testClampAlwaysValidProperty() {
        var seed: UInt64 = 42
        func next() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % 200_000 - 70_000 }
        for _ in 0..<500 {
            let c = SegmentRules.clamp(Segment(name: "x", startMs: next(), endMs: next()), durationMs: dur)
            XCTAssertTrue(SegmentRules.issues(for: c, durationMs: dur).isEmpty, "\(c)")
        }
    }
    func testClampPreservesIdentityAndFlags() {
        var s = Segment(name: "keep", startMs: -1, endMs: 5_000, isEnabled: false, isMuted: true)
        s.crop = Crop(kind: .portrait4x5)
        let c = SegmentRules.clamp(s, durationMs: dur)
        XCTAssertEqual(c.id, s.id); XCTAssertEqual(c.name, "keep"); XCTAssertFalse(c.isEnabled); XCTAssertTrue(c.isMuted)
        XCTAssertEqual(c.crop?.kind, .portrait4x5)
    }
    func testTimecodeEditingValid() {
        let v = TimecodeEditing.validate(startText: "00:00:10.000", endText: "00:00:25.500", videoDurationMs: dur)
        XCTAssertTrue(v.isValid); XCTAssertEqual(v.startMs, 10_000); XCTAssertEqual(v.endMs, 25_500); XCTAssertEqual(v.durationMs, 15_500)
    }
    func testTimecodeEditingErrors() {
        XCTAssertFalse(TimecodeEditing.validate(startText: "nope", endText: "00:00:25.500", videoDurationMs: dur).isValid)
        XCTAssertFalse(TimecodeEditing.validate(startText: "0", endText: "x", videoDurationMs: dur).isValid)
        XCTAssertNotNil(TimecodeEditing.validate(startText: "00:00:30.000", endText: "00:00:10.000", videoDurationMs: dur).error)
        XCTAssertNotNil(TimecodeEditing.validate(startText: "0", endText: "00:02:00.000", videoDurationMs: dur).error)
        XCTAssertNil(TimecodeEditing.validate(startText: "0", endText: "1", videoDurationMs: dur).error)
    }
}
