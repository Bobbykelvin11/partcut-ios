import XCTest
@testable import PartCutCore

final class ViralPlatformTests: XCTestCase {
    func testLengthFitSweetSpots() {
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 32_000, platform: .tiktok), 100)
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 32_000, platform: .facebookReels), 100)
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 32_000, platform: .youtubeShorts), 100)
        XCTAssertLessThan(ViralAnalyzer.lengthFit(durationMs: 32_000, platform: .instagramReels), 100)
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 12_000, platform: .instagramReels), 100)
        XCTAssertLessThan(ViralAnalyzer.lengthFit(durationMs: 12_000, platform: .facebookReels), 100)
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 0, platform: .tiktok), 0)
        XCTAssertEqual(ViralAnalyzer.lengthFit(durationMs: 3_600_000, platform: .tiktok), 10)
    }

    func testShortsPenalisedPastOneMinute() {
        let shorts = ViralAnalyzer.lengthFit(durationMs: 120_000, platform: .youtubeShorts)
        let tiktok = ViralAnalyzer.lengthFit(durationMs: 120_000, platform: .tiktok)
        XCTAssertLessThan(shorts, 60)
        XCTAssertGreaterThan(tiktok, shorts)
    }

    func testLengthFitIsMonotonicAroundSweetSpot() {
        for p in ViralPlatform.allCases {
            var prev = -1
            for s in stride(from: 1, through: Int(p.lengths.sweetLow), by: 1) {
                let v = ViralAnalyzer.lengthFit(durationMs: s * 1000, platform: p)
                XCTAssertGreaterThanOrEqual(v, prev, "\(p) \(s)s"); prev = v
            }
            prev = 101
            for s in stride(from: Int(p.lengths.sweetHigh), through: Int(p.lengths.hardMax), by: 5) {
                let v = ViralAnalyzer.lengthFit(durationMs: s * 1000, platform: p)
                XCTAssertLessThanOrEqual(v, prev, "\(p) \(s)s"); prev = v
            }
        }
    }

    func testAspectFit() {
        XCTAssertEqual(ViralAnalyzer.aspectFit(9.0 / 16), 100)
        XCTAssertEqual(ViralAnalyzer.aspectFit(4.0 / 5), 85)
        XCTAssertEqual(ViralAnalyzer.aspectFit(1), 70)
        XCTAssertEqual(ViralAnalyzer.aspectFit(16.0 / 9), 45)
        XCTAssertEqual(ViralAnalyzer.aspectFit(0), 60)
    }

    func testShortVisualClipFavoursInstagram() {
        var s = VF.strong(durationMs: 12_000)
        s.transcript = nil
        s.visual = VF.visual(faces: 1, close: 1, cuts: 20, motion: 1)
        let r = ViralAnalyzer.report(VF.input(s))
        XCTAssertEqual(r.bestPlatforms.first, .instagramReels, "\(r.platforms)")
        XCTAssertGreaterThan(r.score(for: .instagramReels), r.score(for: .facebookReels))
    }

    func testFortyFiveSecondTalkFavoursTikTokOrFacebook() {
        let r = ViralAnalyzer.report(VF.input(VF.strong(durationMs: 45_000)))
        XCTAssertTrue([.tiktok, .facebookReels, .youtubeShorts].contains(r.bestPlatforms.first!), "\(r.platforms)")
        XCTAssertGreaterThan(r.score(for: .tiktok), r.score(for: .instagramReels))
        XCTAssertEqual(r.bestPlatforms.count, 2)
        XCTAssertEqual(r.platforms.map { $0.platform }, ViralPlatform.allCases)
    }

    func testTwoMinuteClipLosesShorts() {
        let r = ViralAnalyzer.report(VF.input(VF.strong(durationMs: 120_000)))
        XCTAssertGreaterThan(r.score(for: .tiktok), r.score(for: .youtubeShorts))
        XCTAssertFalse(r.bestPlatforms.contains(.youtubeShorts))
    }

    func testLandscapeLowersPlatformScores() {
        var portrait = VF.strong(); portrait.aspect = 9.0 / 16
        var land = portrait; land.aspect = 16.0 / 9
        let a = ViralAnalyzer.report(VF.input(portrait)), b = ViralAnalyzer.report(VF.input(land))
        for p in ViralPlatform.allCases { XCTAssertGreaterThan(a.score(for: p), b.score(for: p)) }
    }

    func testRankedPlatformsTieKeepsOrder() {
        let c = ViralComponents(hook: 0, energy: 0, visual: 0, transcript: nil, length: 0)
        let r = ViralReport(segmentID: UUID(), startMs: 0, endMs: 1, score: 50,
                            platforms: ViralPlatform.allCases.map { PlatformScore(platform: $0, score: 70) },
                            components: c, reasons: [], tips: [], hookTitle: "", caption: "", hashtags: [])
        XCTAssertEqual(r.bestPlatforms, [.tiktok, .facebookReels])
    }
}

final class ViralSortingTests: XCTestCase {
    func make() -> ([Segment], ViralAnalysis) {
        let segs = SplitEngine.splitByParts(durationMs: 120_000, parts: 4)
        let sigs = [VF.weak(durationMs: 30_000), VF.strong(durationMs: 30_000), VF.weak(durationMs: 30_000), VF.strong(durationMs: 30_000)]
        var inputs: [ViralClipInput] = []
        for (s, g) in zip(segs, sigs) { inputs.append(ViralClipInput(segmentID: s.id, name: s.name, startMs: s.startMs, endMs: s.endMs, signals: g)) }
        var a = ViralAnalyzer.analyze(inputs)
        a.reports[1].setScore(90); a.reports[3].setScore(97); a.reports[0].setScore(40); a.reports[2].setScore(60)
        return (segs, a)
    }

    func testSortByOrderKeepsVideoOrder() {
        let (segs, a) = make()
        XCTAssertEqual(ViralSorting.sorted(segs, analysis: a, mode: .order).map { $0.id }, segs.map { $0.id })
        XCTAssertEqual(ViralSorting.sorted(segs, analysis: nil, mode: .score).map { $0.id }, segs.map { $0.id })
    }

    func testSortByScore() {
        let (segs, a) = make()
        XCTAssertEqual(ViralSorting.sorted(segs, analysis: a, mode: .score).map { $0.id }, [segs[3].id, segs[1].id, segs[2].id, segs[0].id])
    }

    func testUnanalyzedAndStaleGoLast() {
        var (segs, a) = make()
        segs[3].endMs -= 1000   // edited after analysis -> stale
        let sorted = ViralSorting.sorted(segs, analysis: a, mode: .score)
        XCTAssertEqual(sorted.last?.id, segs[3].id)
        XCTAssertNil(a.report(for: segs[3]))
        XCTAssertTrue(a.isStale(for: segs))
        a.reports.removeAll()
        XCTAssertEqual(ViralSorting.sorted(segs, analysis: a, mode: .score).map { $0.id }, segs.map { $0.id })
    }

    func testTopPicksAndExportPicks() {
        let (segs, a) = make()
        XCTAssertEqual(ViralSorting.topPicks(segs, analysis: a).map { $0.id }, [segs[1].id, segs[3].id])
        XCTAssertEqual(ViralSorting.exportPicks(segs, analysis: a).map { $0.id }, [segs[1].id, segs[3].id])
        XCTAssertTrue(ViralSorting.topPicks(segs, analysis: nil).isEmpty)
    }

    func testExportPicksFallsBackToStrongThenBest() {
        var (segs, a) = make()
        a.reports[1].setScore(72); a.reports[3].setScore(80)
        XCTAssertEqual(ViralSorting.exportPicks(segs, analysis: a).map { $0.id }, [segs[1].id, segs[3].id])
        for i in 0..<4 { a.reports[i].setScore(30 + i) }
        XCTAssertEqual(ViralSorting.exportPicks(segs, analysis: a).map { $0.id }, [segs[3].id])
    }
}
