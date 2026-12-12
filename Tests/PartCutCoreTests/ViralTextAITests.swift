import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import PartCutCore

final class ViralTextTests: XCTestCase {
    func testHookCategories() {
        XCTAssertTrue(HookDetector.categories(in: "Why is nobody talking about this?").contains(.question))
        XCTAssertTrue(HookDetector.categories(in: "Why is nobody talking about this?").contains(.boldClaim))
        XCTAssertTrue(HookDetector.categories(in: "Wait for it").contains(.curiosityGap))
        XCTAssertTrue(HookDetector.categories(in: "You won\u{2019}t believe this").contains(.curiosityGap))
        XCTAssertTrue(HookDetector.categories(in: "Omo, e shock me, wahala dey").contains(.emotional))
        XCTAssertTrue(HookDetector.categories(in: "So I went to the market yesterday").contains(.story))
        XCTAssertTrue(HookDetector.categories(in: "Follow for part two").contains(.callToAction))
        XCTAssertTrue(HookDetector.categories(in: "3 ways to save money").contains(.number))
        XCTAssertEqual(HookDetector.categories(in: "the kitchen is clean"), [])
        // Whole words only: "following" is not "follow", "shares" is not "share".
        XCTAssertFalse(HookDetector.categories(in: "the following shares").contains(.callToAction))
    }

    func testOpeningUsesWordTimes() {
        let text = "okay so here we go what happened next is crazy"
        let times = [0, 400, 800, 1200, 1600, 3200, 3600, 4000, 4400, 4800]
        let t = HookDetector.analyze(text: text, wordTimesMs: times, durationMs: 10_000)
        XCTAssertEqual(t.openingText, "okay so here we go")
        XCTAssertTrue(t.openingCategories.isEmpty)
        XCTAssertTrue(t.categories.contains(.boldClaim))
        XCTAssertEqual(t.firstWordMs, 0)
        XCTAssertEqual(t.wordCount, 10)
        XCTAssertEqual(t.wordsPerMinute, 60, accuracy: 0.001)
        let noTimes = HookDetector.analyze(text: "Why does this work? Watch", durationMs: 4000)
        XCTAssertTrue(noTimes.openingCategories.contains(.question))
        XCTAssertNil(noTimes.firstWordMs)
    }

    func testKeywords() {
        XCTAssertEqual(HookDetector.keywords(in: "Lagos traffic is crazy. Lagos traffic again, Lagos! money money money", limit: 2), ["lagos", "money"])
        XCTAssertEqual(HookDetector.keywords(in: "about there would really"), [])
    }

    func testCaptionUsesSpokenQuestion() {
        let s = VF.strong()
        let out = CaptionGenerator.generate(signals: s, best: [.tiktok, .facebookReels])
        XCTAssertEqual(out.hookTitle, "Why does nobody tell you this?")
        XCTAssertTrue(out.caption.hasPrefix(out.hookTitle))
        XCTAssertTrue(out.caption.contains("Follow for part 2"))
        XCTAssertEqual(Array(out.hashtags.prefix(5)), ["#fyp", "#foryou", "#viral", "#facebookreels", "#reels"])
        XCTAssertEqual(Set(out.hashtags).count, out.hashtags.count)
        XCTAssertLessThanOrEqual(out.hashtags.count, 8)
        XCTAssertTrue(out.hashtags.contains("#secret"))
    }

    func testCaptionTemplatesWithoutSpeech() {
        var s = VF.strong(); s.transcript = nil
        let a = CaptionGenerator.generate(signals: s, best: [.youtubeShorts], seed: 0)
        XCTAssertFalse(a.hookTitle.isEmpty)
        XCTAssertTrue(a.caption.contains("Subscribe"))
        XCTAssertEqual(a.hashtags, ["#shorts", "#youtubeshorts", "#viral"])
        XCTAssertEqual(a, CaptionGenerator.generate(signals: s, best: [.youtubeShorts], seed: 0), "deterministic")
        s.audio = VF.audio(peaks: 0)
        let g = CaptionGenerator.generate(signals: s, best: [], seed: 4)
        XCTAssertTrue(CaptionGenerator.generic.contains(g.hookTitle))
        XCTAssertTrue(g.hashtags.contains("#fyp"))
    }

    func testSpokenTitleRules() {
        XCTAssertEqual(CaptionGenerator.spokenTitle("this is the best jollof. and more"), "This is the best jollof")
        XCTAssertNil(CaptionGenerator.spokenTitle("hi."))
        XCTAssertNil(CaptionGenerator.spokenTitle(""))
        XCTAssertEqual(CaptionGenerator.hashtag("Jollof Rice!"), "#jollofrice")
        XCTAssertNil(CaptionGenerator.hashtag("!!"))
    }

    func testReasonsAreConcrete() {
        let r = ViralAnalyzer.report(VF.input(VF.strong()))
        XCTAssertGreaterThanOrEqual(r.reasons.count, 2)
        XCTAssertLessThanOrEqual(r.reasons.count, 3)
        XCTAssertTrue(r.reasons.contains { $0.contains("spoken hook") }, "\(r.reasons)")
        XCTAssertTrue(r.reasons.contains { $0 == "High energy & zero dead air" || $0.contains("Ideal 32s length") || $0.contains("Face on screen") }, "\(r.reasons)")
        XCTAssertTrue(r.copyText.contains(r.hookTitle))
        XCTAssertTrue(r.copyText.contains("#fyp") || r.copyText.contains("#reels") || r.copyText.contains("#shorts"))
    }

    func testWeakClipStillGetsTwoReasonsAndTips() {
        let r = ViralAnalyzer.report(VF.input(VF.weak()))
        XCTAssertGreaterThanOrEqual(r.reasons.count, 2)
        XCTAssertTrue(r.tips.contains { $0.contains("quiet first second") })
        XCTAssertLessThanOrEqual(r.tips.count, 2)
    }
}

struct MockReasoner: ViralReasoner {
    let engine: ViralEngine
    let answer: String
    func complete(system: String, user: String) async throws -> String { answer }
}

final class MockHTTP: ViralHTTPClient, @unchecked Sendable {
    var responses: [(Data, Int)]
    var requests: [URLRequest] = []
    init(_ r: [(Data, Int)]) { responses = r }
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        return responses.isEmpty ? (Data(), 500) : responses.removeFirst()
    }
}

final class ViralAITests: XCTestCase {
    func analysis() -> ViralAnalysis {
        ViralAnalyzer.analyze([VF.input(VF.strong()), VF.input(VF.weak(durationMs: 40_000), start: 32_000)])
    }

    func testParseHandlesFencesAndClamps() {
        let text = "Sure!\n```json\n{\"clips\":[{\"id\":1,\"adjust\":25,\"reasons\":[\"A\",\"B\",\"C\",\"D\"],\"hookTitle\":\"Big hook\",\"caption\":\"Cap\",\"hashtags\":[\"fyp\",\"#Lagos Life\",\"viral\"]},{\"id\":\"2\",\"adjust\":-40},{\"id\":9}]}\n```"
        let refs = ViralAI.parse(text, count: 2)!
        XCTAssertEqual(refs.count, 2)
        XCTAssertEqual(refs[0].adjust, 10)
        XCTAssertEqual(refs[0].reasons, ["A", "B", "C"])
        XCTAssertEqual(refs[0].hashtags, ["#fyp", "#lagoslife", "#viral"])
        XCTAssertEqual(refs[1].index, 1)
        XCTAssertEqual(refs[1].adjust, -10)
        XCTAssertNil(refs[1].hookTitle)
        XCTAssertNil(ViralAI.parse("no json here", count: 2))
        XCTAssertNil(ViralAI.parse("{\"clips\":[]}", count: 2))
    }

    func testApplyNudgesScoreAndKeepsTierInSync() {
        let a = analysis()
        let refs = [ViralAIRefinement(index: 1, adjust: -10, reasons: ["Only one"], hookTitle: nil, caption: "New caption", hashtags: ["#a"])]
        let out = ViralAI.apply(refs, to: a.reports, engine: .groq)
        XCTAssertEqual(out[1].score, max(0, a.reports[1].score - 10))
        XCTAssertEqual(out[1].tier, ViralTier.forScore(out[1].score))
        XCTAssertEqual(out[1].reasons, a.reports[1].reasons, "needs 2+ reasons to replace")
        XCTAssertEqual(out[1].caption, "New caption")
        XCTAssertEqual(out[1].hashtags, a.reports[1].hashtags, "needs 3+ hashtags to replace")
        XCTAssertEqual(out[1].engine, .groq)
        XCTAssertEqual(out[0], a.reports[0])
    }

    func testRefineWithReasoner() async throws {
        let a = analysis()
        let answer = "{\"clips\":[{\"id\":1,\"adjust\":-30,\"reasons\":[\"Hook in 2s\",\"Big laugh\"],\"hookTitle\":\"Watch this\"}]}"
        let out = try await ViralAI.refine(a, signals: [VF.strong(), VF.weak()], with: MockReasoner(engine: .appleIntelligence, answer: answer))
        XCTAssertEqual(out.engine, .appleIntelligence)
        XCTAssertEqual(out.reports[0].score, a.reports[0].score - 10)
        XCTAssertEqual(out.reports[0].reasons, ["Hook in 2s", "Big laugh"])
        XCTAssertEqual(out.reports[0].hookTitle, "Watch this")
        XCTAssertEqual(out.reports[1], a.reports[1])
        do {
            _ = try await ViralAI.refine(a, signals: [], with: MockReasoner(engine: .groq, answer: "nope"))
            XCTFail("should throw")
        } catch { XCTAssertEqual(error as? ViralAIError, .badResponse) }
    }

    func testUserPromptMentionsSignals() {
        let a = analysis()
        let p = ViralAI.user(a.reports, signals: [VF.strong(), VF.weak()])
        XCTAssertTrue(p.contains("id 1: 32s"))
        XCTAssertTrue(p.contains("id 2: 40s"))
        XCTAssertTrue(p.contains("said: \"Why does nobody"))
        XCTAssertTrue(p.contains("dead air"))
    }

    func testGroqRequestAndMockNetwork() async throws {
        let key = "gsk_" + String(repeating: "x", count: 30)
        XCTAssertTrue(GroqViralReasoner.isPlausibleKey(key))
        XCTAssertFalse(GroqViralReasoner.isPlausibleKey("sk-abc"))
        XCTAssertFalse(GroqViralReasoner.isPlausibleKey(nil))
        let req = try GroqViralReasoner.makeRequest(model: "m", system: "s", user: "u", apiKey: key)
        XCTAssertEqual(req.url, GroqViralReasoner.endpoint)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer " + key)
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        XCTAssertEqual(body["model"] as? String, "m")

        let ok = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "{\"clips\":[{\"id\":1,\"adjust\":4}]}"]]]])
        let http = MockHTTP([(Data(), 500), (ok, 200)])   // first model fails, second answers
        let groq = GroqViralReasoner(apiKey: key, client: http)
        let a = analysis()
        let out = try await ViralAI.refine(a, signals: [], with: groq)
        XCTAssertEqual(http.requests.count, 2)
        XCTAssertEqual(out.engine, .groq)
        XCTAssertEqual(out.reports[0].score, min(100, a.reports[0].score + 4))
    }

    func testGroqBadKeyStopsImmediately() async {
        let http = MockHTTP([(Data(), 401), (Data(), 200)])
        let groq = GroqViralReasoner(apiKey: "gsk_" + String(repeating: "y", count: 30), client: http)
        do { _ = try await groq.complete(system: "s", user: "u"); XCTFail() }
        catch { XCTAssertEqual(error as? ViralAIError, .http(401)) }
        XCTAssertEqual(http.requests.count, 1)
        let noKey = GroqViralReasoner(apiKey: "", client: http)
        do { _ = try await noKey.complete(system: "s", user: "u"); XCTFail() }
        catch { XCTAssertEqual(error as? ViralAIError, .unavailable("No Groq key saved")) }
    }
}

final class ViralProjectTests: XCTestCase {
    func testProjectRoundTripWithViral() throws {
        var p = Project(name: "Talk", createdAt: Date(timeIntervalSince1970: 1_700_000_000), updatedAt: Date(timeIntervalSince1970: 1_700_000_100),
                        sourceFileName: "source.mov", durationMs: 72_000,
                        segments: SplitEngine.splitByParts(durationMs: 72_000, parts: 2))
        let inputs = p.segments.map { ViralClipInput(segmentID: $0.id, name: $0.name, startMs: $0.startMs, endMs: $0.endMs, signals: VF.strong(durationMs: $0.durationMs)) }
        p.viral = ViralAnalyzer.analyze(inputs, language: "en-NG", notes: ["Speech skipped"], now: Date(timeIntervalSince1970: 1_700_000_050))
        let data = try ProjectCoding.encode(p)
        let back = try ProjectCoding.decode(data)
        XCTAssertEqual(back, p)
        XCTAssertEqual(back.viral?.language, "en-NG")
        XCTAssertEqual(back.viral?.reports.count, 2)
        XCTAssertNotNil(back.viral?.report(for: back.segments[0]))
        XCTAssertEqual(back.viral?.topPicks.count, p.viral?.topPicks.count)
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"viral\""))
        XCTAssertTrue(json.contains("\"isTopPick\""))
        // Saved to disk and loaded back.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("pc-viral-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ProjectStore(root: root)
        try store.save(p)
        XCTAssertEqual(store.loadAll().projects.first?.viral, p.viral)
    }

    func testOldProjectsWithoutViralStillOpen() throws {
        let p = Project(name: "Old", createdAt: Date(timeIntervalSince1970: 1_700_000_000), updatedAt: Date(timeIntervalSince1970: 1_700_000_000), sourceFileName: "s.mov", durationMs: 5000)
        var obj = try JSONSerialization.jsonObject(with: ProjectCoding.encode(p)) as! [String: Any]
        XCTAssertNil(obj["viral"])
        obj["viral"] = ["reports": "garbage"]
        let damaged = try JSONSerialization.data(withJSONObject: obj)
        let back = try ProjectCoding.decode(damaged)
        XCTAssertNil(back.viral)
        XCTAssertEqual(back.name, "Old")
    }

    func testAnalysisDecodesWithMissingFields() throws {
        let a = try JSONDecoder().decode(ViralAnalysis.self, from: Data("{}".utf8))
        XCTAssertEqual(a.reports, [])
        XCTAssertEqual(a.language, "en-US")
        XCTAssertEqual(a.engine, .smart)
    }
}
