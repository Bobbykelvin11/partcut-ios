import XCTest
@testable import PartCutCore

final class SizeEstimateTests: XCTestCase {
    func project(audio: Bool = true) -> Project {
        Project(name: "v", createdAt: Date(timeIntervalSince1970: 1_700_000_000), updatedAt: Date(timeIntervalSince1970: 1_700_000_000), sourceFileName: "a.mov", durationMs: 100_000, width: 1920, height: 1080, hasAudio: audio,
                sourceBytes: 100_000_000, audioBitrate: 128_000)
    }

    func testProportionalToDuration() {
        let p = project()
        let a = Segment(name: "a", startMs: 0, endMs: 25_000)
        let e = SizeEstimator.estimate(project: p, segment: a)
        XCTAssertEqual(Double(e.bytes), 25_000_000, accuracy: 1)
        XCTAssertFalse(e.isApproximate)
    }
    func testPartsAddUpToSource() {
        let p = project()
        let segs = SplitEngine.splitByParts(durationMs: p.durationMs, parts: 7)
        let total = SizeEstimator.totalBytes(project: p, segments: segs)
        XCTAssertEqual(Double(total), 100_000_000, accuracy: 10)
    }
    func testMutedIsSmaller() {
        let p = project()
        var s = Segment(name: "a", startMs: 0, endMs: 50_000)
        let loud = SizeEstimator.estimate(project: p, segment: s).bytes
        s.isMuted = true
        let quiet = SizeEstimator.estimate(project: p, segment: s).bytes
        XCTAssertEqual(loud - quiet, 800_000, accuracy: 2) // 128 kbit/s * 50 s = 800 kB
    }
    func testNoAudioSourceUnaffectedByMute() {
        let p = project(audio: false)
        var s = Segment(name: "a", startMs: 0, endMs: 50_000)
        let a = SizeEstimator.estimate(project: p, segment: s).bytes
        s.isMuted = true
        XCTAssertEqual(a, SizeEstimator.estimate(project: p, segment: s).bytes)
    }
    func testCropShrinksAndIsApproximate() {
        var p = project()
        let s = Segment(name: "a", startMs: 0, endMs: 50_000)
        let full = SizeEstimator.estimate(project: p, segment: s)
        p.defaultCrop = Crop(kind: .portrait9x16)
        let cropped = SizeEstimator.estimate(project: p, segment: s)
        XCTAssertLessThan(cropped.bytes, full.bytes)
        XCTAssertTrue(cropped.isApproximate)
        XCTAssertTrue(cropped.label.hasPrefix("~"))
    }
    func testWatermarkMarksApproximateButSameSize() {
        var p = project()
        let s = Segment(name: "a", startMs: 0, endMs: 50_000)
        let a = SizeEstimator.estimate(project: p, segment: s)
        p.watermark = Watermark(isEnabled: true, text: "hi")
        let b = SizeEstimator.estimate(project: p, segment: s)
        XCTAssertEqual(a.bytes, b.bytes); XCTAssertTrue(b.isApproximate)
    }
    func testUnknownSourceSizeIsZero() {
        var p = project(); p.sourceBytes = 0
        XCTAssertEqual(SizeEstimator.estimate(project: p, segment: Segment(name: "a", startMs: 0, endMs: 1000)).bytes, 0)
    }
    func testLiveUpdateAfterSplit() {
        let p = project()
        let base = SplitEngine.splitByParts(durationMs: p.durationMs, parts: 1)
        let out = SplitEngine.splitAtPlayhead(base, atMs: 30_000)!
        XCTAssertEqual(Double(SizeEstimator.estimate(project: p, segment: out.segments[0]).bytes), 30_000_000, accuracy: 1)
        XCTAssertEqual(Double(SizeEstimator.estimate(project: p, segment: out.segments[1]).bytes), 70_000_000, accuracy: 1)
    }
    func testProjectJSONKeepsSizeFields() throws {
        let p = project()
        XCTAssertEqual(try ProjectCoding.decode(try ProjectCoding.encode(p)), p)
    }
}
