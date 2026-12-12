import XCTest
@testable import PartCutCore

/// Shared builders for viral tests.
enum VF {
    static func audio(punch: Double = 0.9, meanDb: Double = -18, dead: Double = 0, peaks: Double = 6, pacing: Double = 0.7, silentStart: Bool = false) -> AudioSignals {
        AudioSignals(meanDb: meanDb, hookDb: meanDb + 2, hookPunch: punch, peaksPerMinute: peaks, deadAirRatio: dead, pacingVariation: pacing, silentStart: silentStart)
    }
    static func visual(faces: Double = 0.9, close: Double = 0.7, cuts: Double = 12, motion: Double = 0.6, luma: Double = 0.5, first: Bool = true) -> VisualSignals {
        VisualSignals(facePresence: faces, closeUpRatio: close, sceneChangesPerMinute: cuts, motion: motion, meanBrightness: luma, firstFrameFace: first)
    }
    static func strong(durationMs: Int = 32_000) -> ViralSignals {
        let t = HookDetector.analyze(text: "Why does nobody tell you this? Wait for it, the secret is crazy and you won't believe it.",
                                     wordTimesMs: nil, durationMs: durationMs)
        return ViralSignals(durationMs: durationMs, aspect: 9.0 / 16, audio: audio(), visual: visual(), transcript: t)
    }
    static func weak(durationMs: Int = 240_000) -> ViralSignals {
        ViralSignals(durationMs: durationMs, aspect: 16.0 / 9,
                     audio: audio(punch: 0.05, meanDb: -50, dead: 0.7, peaks: 0, pacing: 0.05, silentStart: true),
                     visual: visual(faces: 0, close: 0, cuts: 0, motion: 0, luma: 0.08, first: false), transcript: nil)
    }
    static func input(_ s: ViralSignals, start: Int = 0) -> ViralClipInput {
        ViralClipInput(segmentID: UUID(), name: "Part", startMs: start, endMs: start + s.durationMs, signals: s)
    }
}

final class ViralScoreTests: XCTestCase {
    func testClampAndTiers() {
        XCTAssertEqual(ViralAnalyzer.clamp(150), 100)
        XCTAssertEqual(ViralAnalyzer.clamp(-20), 0)
        XCTAssertEqual(ViralAnalyzer.clamp(Double.nan), 0)
        XCTAssertEqual(ViralTier.forScore(100), .blowUp)
        XCTAssertEqual(ViralTier.forScore(85), .blowUp)
        XCTAssertEqual(ViralTier.forScore(84), .strong)
        XCTAssertEqual(ViralTier.forScore(70), .strong)
        XCTAssertEqual(ViralTier.forScore(69), .solid)
        XCTAssertEqual(ViralTier.forScore(50), .solid)
        XCTAssertEqual(ViralTier.forScore(49), .low)
        XCTAssertEqual(ViralTier.forScore(0), .low)
        XCTAssertTrue(ViralTier.blowUp.title.contains("Likely to Blow Up"))
        XCTAssertTrue(ViralTier.strong.title.contains("Strong Performer"))
        XCTAssertTrue(ViralTier.solid.title.contains("Solid Clip"))
        XCTAssertEqual(ViralTier.low.title, "Low Viral Potential")
    }

    func testReportInitClampsAndMarksTopPick() {
        let c = ViralComponents(hook: 1, energy: 1, visual: 1, transcript: nil, length: 1)
        let hi = ViralReport(segmentID: UUID(), startMs: 0, endMs: 1, score: 140, platforms: [], components: c, reasons: [], tips: [], hookTitle: "", caption: "", hashtags: [])
        XCTAssertEqual(hi.score, 100); XCTAssertTrue(hi.isTopPick); XCTAssertEqual(hi.tier, .blowUp)
        var r = ViralReport(segmentID: UUID(), startMs: 0, endMs: 1, score: 84, platforms: [], components: c, reasons: [], tips: [], hookTitle: "", caption: "", hashtags: [])
        XCTAssertFalse(r.isTopPick); XCTAssertEqual(r.tier, .strong)
        r.setScore(85); XCTAssertTrue(r.isTopPick)
        r.setScore(-5); XCTAssertEqual(r.score, 0); XCTAssertEqual(r.tier, .low); XCTAssertFalse(r.isTopPick)
    }

    func testStrongClipIsLikelyToBlowUp() {
        let r = ViralAnalyzer.report(VF.input(VF.strong()))
        XCTAssertGreaterThanOrEqual(r.score, 85, "score \(r.score) \(r.components)")
        XCTAssertTrue(r.isTopPick)
        XCTAssertEqual(r.tier, .blowUp)
        XCTAssertNotNil(r.components.transcript)
    }

    func testWeakClipIsLow() {
        let r = ViralAnalyzer.report(VF.input(VF.weak()))
        XCTAssertLessThan(r.score, 50, "score \(r.score)")
        XCTAssertEqual(r.tier, .low)
        XCTAssertFalse(r.isTopPick)
        XCTAssertFalse(r.tips.isEmpty)
    }

    func testScoresAlwaysInRange() {
        let extremes: [ViralSignals] = [
            ViralSignals(durationMs: 0, aspect: 0),
            ViralSignals(durationMs: 10_000_000, aspect: .infinity, audio: VF.audio(punch: 5, meanDb: 30, dead: -3, peaks: 999, pacing: 9)),
            VF.strong(), VF.weak(),
        ]
        for s in extremes {
            let r = ViralAnalyzer.report(VF.input(s))
            XCTAssertTrue((0...100).contains(r.score))
            for p in r.platforms { XCTAssertTrue((0...100).contains(p.score)) }
            for v in [r.components.hook, r.components.energy, r.components.visual, r.components.length] { XCTAssertTrue((0...100).contains(v)) }
        }
    }

    func testHookWeighting() {
        var a = VF.strong(); a.audio = VF.audio(punch: 1)
        var b = VF.strong(); b.audio = VF.audio(punch: 0.1)
        XCTAssertGreaterThan(ViralAnalyzer.hookScore(a), ViralAnalyzer.hookScore(b))
        // A spoken hook in the opening beats the same clip with a flat opening line.
        var spoken = VF.strong()
        var flat = VF.strong()
        flat.transcript = HookDetector.analyze(text: "okay so um yeah here we go and this is the kitchen", durationMs: 32_000)
        XCTAssertGreaterThan(ViralAnalyzer.hookScore(spoken), ViralAnalyzer.hookScore(flat))
        spoken.visual = VF.visual(first: false)
        XCTAssertLessThan(ViralAnalyzer.hookScore(spoken), ViralAnalyzer.hookScore(VF.strong()))
        XCTAssertGreaterThan(ViralAnalyzer.report(VF.input(VF.strong())).score, ViralAnalyzer.report(VF.input(flat)).score)
    }

    func testEnergyAndPacingWeighting() {
        var lively = VF.strong(); lively.transcript = nil
        var dead = lively; dead.audio = VF.audio(dead: 0.6, peaks: 0, pacing: 0.1)
        XCTAssertGreaterThan(ViralAnalyzer.energyScore(lively), ViralAnalyzer.energyScore(dead))
        var quiet = lively; quiet.audio = VF.audio(meanDb: -42)
        XCTAssertGreaterThan(ViralAnalyzer.energyScore(lively), ViralAnalyzer.energyScore(quiet))
        var noAudio = lively; noAudio.audio = nil
        XCTAssertEqual(ViralAnalyzer.energyScore(noAudio), 40)
    }

    func testVisualWeighting() {
        let faces = VF.strong()
        var none = faces; none.visual = VF.visual(faces: 0, close: 0, cuts: 0, motion: 0)
        XCTAssertGreaterThan(ViralAnalyzer.visualScore(faces), ViralAnalyzer.visualScore(none) + 30)
        var dark = faces; dark.visual = VF.visual(luma: 0.02)
        XCTAssertGreaterThan(ViralAnalyzer.visualScore(faces), ViralAnalyzer.visualScore(dark))
    }

    func testOverallRedistributesWithoutSpeech() {
        let c = ViralComponents(hook: 80, energy: 80, visual: 80, transcript: nil, length: 80)
        XCTAssertEqual(ViralAnalyzer.overall(c), 80)
        let withSpeech = ViralComponents(hook: 80, energy: 80, visual: 80, transcript: 0, length: 80)
        XCTAssertLessThan(ViralAnalyzer.overall(withSpeech), 80)
        XCTAssertNil(ViralAnalyzer.transcriptScore(ViralSignals(durationMs: 1000, aspect: 1, transcript: HookDetector.analyze(text: "hi", durationMs: 1000))))
    }

    func testAnalyzeMarksTopPicksOnly() {
        let inputs = [VF.input(VF.weak(durationMs: 30_000)), VF.input(VF.strong(), start: 30_000), VF.input(VF.weak(), start: 62_000)]
        let a = ViralAnalyzer.analyze(inputs, language: "en-NG")
        XCTAssertEqual(a.reports.count, 3)
        XCTAssertEqual(a.language, "en-NG")
        XCTAssertEqual(a.topPicks.map { $0.segmentID }, [inputs[1].segmentID])
        XCTAssertEqual(a.engine, .smart)
    }

    func testAudioAnalysisFromWindows() {
        // 1 s silence, then loud talking with a few spikes, 10 s total at 100 ms windows.
        var w = [Float](repeating: 0.0005, count: 10)
        for i in 0..<90 { w.append(i % 15 == 7 ? 0.6 : 0.12) }
        let s = AudioAnalysis.signals(rmsWindows: w, windowMs: 100)!
        XCTAssertTrue(s.silentStart)
        XCTAssertEqual(s.deadAirRatio, 0.1, accuracy: 0.001)
        XCTAssertGreaterThan(s.peaksPerMinute, 20)
        XCTAssertTrue((0...1).contains(s.hookPunch))
        let loud = AudioAnalysis.signals(rmsWindows: [Float](repeating: 0.2, count: 100), windowMs: 100)!
        XCTAssertFalse(loud.silentStart)
        XCTAssertEqual(loud.deadAirRatio, 0)
        XCTAssertGreaterThan(loud.hookPunch, s.hookPunch)
        XCTAssertNil(AudioAnalysis.signals(rmsWindows: [], windowMs: 100))
        // Short quiet blips (< 0.7 s) are not dead air.
        var blips = [Float](repeating: 0.2, count: 50)
        for i in stride(from: 5, to: 50, by: 10) { blips[i] = 0.0001 }
        XCTAssertEqual(AudioAnalysis.signals(rmsWindows: blips, windowMs: 100)!.deadAirRatio, 0)
    }

    func testVisualAnalysisFromFrames() {
        let dark = [Double](repeating: 0.1, count: 64), bright = [Double](repeating: 0.9, count: 64)
        let frames = (0..<6).map { i in
            FrameSample(timeMs: i * 5000, faceCount: i < 3 ? 1 : 0, largestFaceArea: i == 0 ? 0.2 : 0.01, luma: 0.5, grid: i % 2 == 0 ? dark : bright)
        }
        let v = VisualAnalysis.signals(frames: frames.reversed(), durationMs: 30_000)!
        XCTAssertEqual(v.facePresence, 0.5, accuracy: 0.001)
        XCTAssertEqual(v.closeUpRatio, 1.0 / 6, accuracy: 0.001)
        XCTAssertEqual(v.sceneChangesPerMinute, 10, accuracy: 0.001)
        XCTAssertTrue(v.firstFrameFace)
        XCTAssertEqual(v.motion, 1)
        XCTAssertNil(VisualAnalysis.signals(frames: [], durationMs: 1000))
        XCTAssertEqual(VisualAnalysis.signals(frames: [frames[0]], durationMs: 1000)!.sceneChangesPerMinute, 0)
    }
}
