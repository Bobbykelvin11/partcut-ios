import Foundation

// MARK: - Platforms, tiers, engines

/// The short-video platforms PartCut scores every split for.
public enum ViralPlatform: String, Codable, CaseIterable, Sendable, Identifiable {
    case tiktok, facebookReels, instagramReels, youtubeShorts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tiktok: return "TikTok"
        case .facebookReels: return "Facebook Reels"
        case .instagramReels: return "Instagram Reels"
        case .youtubeShorts: return "YouTube Shorts"
        }
    }

    public var shortTitle: String {
        switch self {
        case .tiktok: return "TikTok"
        case .facebookReels: return "FB Reels"
        case .instagramReels: return "IG Reels"
        case .youtubeShorts: return "Shorts"
        }
    }

    /// Length windows in seconds: below okMin is "too short", sweetLow...sweetHigh scores 100,
    /// up to okMax still works, hardMax is the practical ceiling.
    public var lengths: (okMin: Double, sweetLow: Double, sweetHigh: Double, okMax: Double, hardMax: Double) {
        switch self {
        case .tiktok: return (9, 21, 60, 180, 600)
        case .facebookReels: return (10, 30, 60, 90, 180)
        case .instagramReels: return (5, 7, 30, 90, 180)
        case .youtubeShorts: return (10, 25, 58, 60, 180)
        }
    }

    public var hashtags: [String] {
        switch self {
        case .tiktok: return ["#fyp", "#foryou", "#viral"]
        case .facebookReels: return ["#facebookreels", "#reels", "#viral"]
        case .instagramReels: return ["#reels", "#explorepage", "#viral"]
        case .youtubeShorts: return ["#shorts", "#youtubeshorts", "#viral"]
        }
    }

    public var callToAction: String {
        switch self {
        case .tiktok: return "Follow for part 2 \u{1F449}"
        case .facebookReels: return "Share this with someone who needs to see it \u{1F64C}"
        case .instagramReels: return "Save this and send it to a friend \u{1F4E9}"
        case .youtubeShorts: return "Subscribe for more \u{1F514}"
        }
    }
}

public enum ViralTier: String, Codable, Sendable, CaseIterable {
    case blowUp, strong, solid, low

    public static func forScore(_ score: Int) -> ViralTier {
        switch score {
        case 85...: return .blowUp
        case 70...84: return .strong
        case 50...69: return .solid
        default: return .low
        }
    }

    public var title: String {
        switch self {
        case .blowUp: return "\u{1F525} Likely to Blow Up"
        case .strong: return "\u{26A1} Strong Performer"
        case .solid: return "\u{1F44D} Solid Clip"
        case .low: return "Low Viral Potential"
        }
    }
}

public enum ViralEngine: String, Codable, Sendable {
    case smart, appleIntelligence, groq

    public var title: String {
        switch self {
        case .smart: return "Smart Viral Scorer (on-device)"
        case .appleIntelligence: return "Apple Intelligence (on-device)"
        case .groq: return "Groq AI (your free key)"
        }
    }
}

// MARK: - Raw signals

/// Loudness / pacing of one split, measured from its audio.
public struct AudioSignals: Codable, Equatable, Sendable {
    /// Average loudness in dBFS (-60 = silence, 0 = full scale).
    public var meanDb: Double
    /// Average loudness of the first 3 seconds.
    public var hookDb: Double
    /// 0...1: how hard the opening 3 seconds hit.
    public var hookPunch: Double
    /// Short loud bursts (laughs, reactions, punchlines) per minute.
    public var peaksPerMinute: Double
    /// 0...1 share of the clip that is dead air (quiet stretches of 0.7 s or more).
    public var deadAirRatio: Double
    /// 0...1 how much the loudness moves around (flat = 0, lively = 1).
    public var pacingVariation: Double
    /// True when the very first second is silent.
    public var silentStart: Bool

    public init(meanDb: Double, hookDb: Double, hookPunch: Double, peaksPerMinute: Double,
                deadAirRatio: Double, pacingVariation: Double, silentStart: Bool) {
        self.meanDb = meanDb; self.hookDb = hookDb; self.hookPunch = hookPunch
        self.peaksPerMinute = peaksPerMinute; self.deadAirRatio = deadAirRatio
        self.pacingVariation = pacingVariation; self.silentStart = silentStart
    }
}

/// One sampled frame, already reduced to numbers by the app (Vision + an 8x8 grayscale thumbnail).
public struct FrameSample: Equatable, Sendable {
    public var timeMs: Int
    public var faceCount: Int
    /// Largest face as a share of the frame area (0...1).
    public var largestFaceArea: Double
    /// Average brightness 0...1.
    public var luma: Double
    /// Tiny grayscale thumbnail (0...1 values), used to spot scene cuts.
    public var grid: [Double]

    public init(timeMs: Int, faceCount: Int, largestFaceArea: Double, luma: Double, grid: [Double]) {
        self.timeMs = timeMs; self.faceCount = faceCount; self.largestFaceArea = largestFaceArea
        self.luma = luma; self.grid = grid
    }
}

public struct VisualSignals: Codable, Equatable, Sendable {
    /// 0...1 share of sampled frames with a face.
    public var facePresence: Double
    /// 0...1 share of sampled frames with a close-up face (6%+ of the frame).
    public var closeUpRatio: Double
    public var sceneChangesPerMinute: Double
    /// 0...1 average frame-to-frame change.
    public var motion: Double
    public var meanBrightness: Double
    public var firstFrameFace: Bool

    public init(facePresence: Double, closeUpRatio: Double, sceneChangesPerMinute: Double,
                motion: Double, meanBrightness: Double, firstFrameFace: Bool) {
        self.facePresence = facePresence; self.closeUpRatio = closeUpRatio
        self.sceneChangesPerMinute = sceneChangesPerMinute; self.motion = motion
        self.meanBrightness = meanBrightness; self.firstFrameFace = firstFrameFace
    }
}

public enum HookCategory: String, Codable, Sendable, CaseIterable {
    case question, boldClaim, curiosityGap, emotional, story, callToAction, number

    public var title: String {
        switch self {
        case .question: return "question"
        case .boldClaim: return "bold claim"
        case .curiosityGap: return "curiosity gap"
        case .emotional: return "emotional trigger"
        case .story: return "story payoff"
        case .callToAction: return "call to action"
        case .number: return "number / list"
        }
    }
}

public struct TranscriptSignals: Codable, Equatable, Sendable {
    public var text: String
    public var wordCount: Int
    public var wordsPerMinute: Double
    /// Every hook pattern found anywhere in the split.
    public var categories: [HookCategory]
    /// Hook patterns found in the opening ~3 seconds.
    public var openingCategories: [HookCategory]
    /// Words spoken in the opening ~3 seconds.
    public var openingText: String
    /// When the first word is spoken (ms from the start of the split), if known.
    public var firstWordMs: Int?

    public init(text: String, wordCount: Int, wordsPerMinute: Double, categories: [HookCategory],
                openingCategories: [HookCategory], openingText: String, firstWordMs: Int?) {
        self.text = text; self.wordCount = wordCount; self.wordsPerMinute = wordsPerMinute
        self.categories = categories; self.openingCategories = openingCategories
        self.openingText = openingText; self.firstWordMs = firstWordMs
    }
}

/// Everything measured for one split.
public struct ViralSignals: Codable, Equatable, Sendable {
    public var durationMs: Int
    /// Output width / height (after crop). 0.5625 = 9:16.
    public var aspect: Double
    public var audio: AudioSignals?
    public var visual: VisualSignals?
    public var transcript: TranscriptSignals?

    public init(durationMs: Int, aspect: Double, audio: AudioSignals? = nil, visual: VisualSignals? = nil, transcript: TranscriptSignals? = nil) {
        self.durationMs = durationMs; self.aspect = aspect
        self.audio = audio; self.visual = visual; self.transcript = transcript
    }
}

// MARK: - Results

public struct PlatformScore: Codable, Equatable, Sendable {
    public var platform: ViralPlatform
    public var score: Int
    public init(platform: ViralPlatform, score: Int) { self.platform = platform; self.score = score }
}

public struct ViralComponents: Codable, Equatable, Sendable {
    public var hook: Int
    public var energy: Int
    public var visual: Int
    /// nil when no speech was available.
    public var transcript: Int?
    public var length: Int
    public init(hook: Int, energy: Int, visual: Int, transcript: Int?, length: Int) {
        self.hook = hook; self.energy = energy; self.visual = visual; self.transcript = transcript; self.length = length
    }
}

public struct ViralReport: Codable, Equatable, Sendable, Identifiable {
    public var segmentID: UUID
    public var startMs: Int
    public var endMs: Int
    public var score: Int
    public var tier: ViralTier
    public var isTopPick: Bool
    public var platforms: [PlatformScore]
    public var components: ViralComponents
    public var reasons: [String]
    public var tips: [String]
    public var hookTitle: String
    public var caption: String
    public var hashtags: [String]
    public var engine: ViralEngine
    public var transcriptExcerpt: String?

    public var id: UUID { segmentID }

    public init(segmentID: UUID, startMs: Int, endMs: Int, score: Int, platforms: [PlatformScore],
                components: ViralComponents, reasons: [String], tips: [String], hookTitle: String,
                caption: String, hashtags: [String], engine: ViralEngine = .smart, transcriptExcerpt: String? = nil) {
        self.segmentID = segmentID; self.startMs = startMs; self.endMs = endMs
        let s = ViralAnalyzer.clamp(score)
        self.score = s; self.tier = ViralTier.forScore(s); self.isTopPick = s >= ViralAnalyzer.topPickThreshold
        self.platforms = platforms; self.components = components; self.reasons = reasons; self.tips = tips
        self.hookTitle = hookTitle; self.caption = caption; self.hashtags = hashtags
        self.engine = engine; self.transcriptExcerpt = transcriptExcerpt
    }

    /// Changes the score and keeps tier / Top Pick in sync.
    public mutating func setScore(_ value: Int) {
        score = ViralAnalyzer.clamp(value)
        tier = ViralTier.forScore(score)
        isTopPick = score >= ViralAnalyzer.topPickThreshold
    }

    /// Platforms best first (ties keep TikTok, FB, IG, Shorts order).
    public var rankedPlatforms: [PlatformScore] {
        platforms.enumerated().sorted { a, b in
            a.element.score != b.element.score ? a.element.score > b.element.score : a.offset < b.offset
        }.map { $0.element }
    }

    public var bestPlatforms: [ViralPlatform] { Array(rankedPlatforms.prefix(2).map { $0.platform }) }

    public func score(for p: ViralPlatform) -> Int { platforms.first(where: { $0.platform == p })?.score ?? 0 }

    /// Title, caption and hashtags ready to paste.
    public var copyText: String {
        [hookTitle, caption, hashtags.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

/// Saved inside the project JSON so scores survive closing the app.
public struct ViralAnalysis: Codable, Equatable, Sendable {
    public var reports: [ViralReport]
    public var language: String
    public var analyzedAt: Date
    public var engine: ViralEngine
    /// Short note on what was (not) used, e.g. "Speech skipped: permission denied".
    public var notes: [String]

    public init(reports: [ViralReport], language: String = "en-US", analyzedAt: Date = Date(), engine: ViralEngine = .smart, notes: [String] = []) {
        self.reports = reports; self.language = language; self.analyzedAt = analyzedAt; self.engine = engine; self.notes = notes
    }

    private enum CodingKeys: String, CodingKey { case reports, language, analyzedAt, engine, notes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reports = try c.decodeIfPresent([ViralReport].self, forKey: .reports) ?? []
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "en-US"
        analyzedAt = try c.decodeIfPresent(Date.self, forKey: .analyzedAt) ?? Date()
        engine = try c.decodeIfPresent(ViralEngine.self, forKey: .engine) ?? .smart
        notes = try c.decodeIfPresent([String].self, forKey: .notes) ?? []
    }

    /// The report for this split, only if its times haven't changed since the analysis.
    public func report(for s: Segment) -> ViralReport? {
        reports.first(where: { $0.segmentID == s.id && $0.startMs == s.startMs && $0.endMs == s.endMs })
    }

    public func isStale(for segments: [Segment]) -> Bool {
        segments.contains { report(for: $0) == nil }
    }

    public var topPicks: [ViralReport] { reports.filter { $0.isTopPick } }
}

// MARK: - Signal extraction helpers (pure math, tested on Linux)

public enum AudioAnalysis {
    public static let silenceDb = -45.0
    public static let deadAirMinMs = 700

    public static func db(_ rms: Float) -> Double { max(-60, 20 * log10(max(Double(rms), 1e-6))) }

    /// rmsWindows: linear RMS (0...1) of consecutive windows of windowMs each. nil when there is no audio.
    public static func signals(rmsWindows: [Float], windowMs: Int) -> AudioSignals? {
        guard !rmsWindows.isEmpty, windowMs > 0 else { return nil }
        let dbs = rmsWindows.map(db)
        let n = Double(dbs.count)
        let mean = dbs.reduce(0, +) / n
        let hookCount = max(1, min(dbs.count, 3000 / windowMs))
        let hook = Array(dbs.prefix(hookCount))
        let hookDb = hook.reduce(0, +) / Double(hook.count)
        let firstSecond = Array(dbs.prefix(max(1, 1000 / windowMs)))
        let silentStart = firstSecond.allSatisfy { $0 < silenceDb }

        // Dead air: runs of quiet windows at least deadAirMinMs long.
        let minRun = max(1, deadAirMinMs / windowMs)
        var dead = 0, run = 0
        for d in dbs {
            if d < silenceDb { run += 1 } else { if run >= minRun { dead += run }; run = 0 }
        }
        if run >= minRun { dead += run }
        let deadRatio = Double(dead) / n

        // Peaks: local maxima 6 dB over the average and over -30 dBFS, at least 500 ms apart.
        let gap = max(1, 500 / windowMs)
        var peaks = 0, last = -gap
        if dbs.count >= 3 {
            for i in 1..<(dbs.count - 1) where dbs[i] >= mean + 6 && dbs[i] > -30 && dbs[i] >= dbs[i - 1] && dbs[i] >= dbs[i + 1] && i - last >= gap {
                peaks += 1; last = i
            }
        }
        let minutes = max(n * Double(windowMs) / 60000, 1.0 / 60)
        let variance = dbs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / n
        let pacing = ViralAnalyzer.unit(sqrt(variance) / 12)

        let absolute = ViralAnalyzer.unit((hookDb + 45) / 33)        // -45 dB -> 0, -12 dB -> 1
        let relative = ViralAnalyzer.unit((hookDb - mean + 6) / 12)  // louder than the rest = punchier
        var punch = 0.6 * absolute + 0.4 * relative
        if silentStart { punch *= 0.6 }
        return AudioSignals(meanDb: mean, hookDb: hookDb, hookPunch: ViralAnalyzer.unit(punch),
                            peaksPerMinute: Double(peaks) / minutes, deadAirRatio: ViralAnalyzer.unit(deadRatio),
                            pacingVariation: pacing, silentStart: silentStart)
    }
}

public enum VisualAnalysis {
    public static let closeUpArea = 0.06
    public static let sceneCutDiff = 0.18

    public static func signals(frames: [FrameSample], durationMs: Int) -> VisualSignals? {
        guard !frames.isEmpty else { return nil }
        let sorted = frames.sorted { $0.timeMs < $1.timeMs }
        let n = Double(sorted.count)
        let faces = Double(sorted.filter { $0.faceCount > 0 }.count) / n
        let close = Double(sorted.filter { $0.largestFaceArea >= closeUpArea }.count) / n
        var cuts = 0
        var diffs: [Double] = []
        for i in 1..<max(sorted.count, 1) where i < sorted.count {
            let a = sorted[i - 1].grid, b = sorted[i].grid
            guard !a.isEmpty, a.count == b.count else { continue }
            let d = zip(a, b).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(a.count)
            diffs.append(d)
            if d >= sceneCutDiff { cuts += 1 }
        }
        let minutes = max(Double(durationMs) / 60000, 1.0 / 60)
        let motion = diffs.isEmpty ? 0 : ViralAnalyzer.unit((diffs.reduce(0, +) / Double(diffs.count)) / 0.25)
        let luma = sorted.reduce(0) { $0 + $1.luma } / n
        return VisualSignals(facePresence: faces, closeUpRatio: close, sceneChangesPerMinute: Double(cuts) / minutes,
                             motion: motion, meanBrightness: ViralAnalyzer.unit(luma), firstFrameFace: sorted[0].faceCount > 0)
    }
}

// MARK: - Scorer

public enum ViralSortMode: String, CaseIterable, Identifiable, Sendable {
    case order, score
    public var id: String { rawValue }
    public var title: String { self == .order ? "Order" : "Highest Viral Score" }
}

/// One split going into the analyzer.
public struct ViralClipInput: Sendable {
    public var segmentID: UUID
    public var name: String
    public var startMs: Int
    public var endMs: Int
    public var signals: ViralSignals
    public init(segmentID: UUID, name: String, startMs: Int, endMs: Int, signals: ViralSignals) {
        self.segmentID = segmentID; self.name = name; self.startMs = startMs; self.endMs = endMs; self.signals = signals
    }
}

/// Tier 3 of the AI cascade: a deterministic, offline viral scorer. Always works, costs nothing.
public enum ViralAnalyzer {
    public static let topPickThreshold = 85

    public static func clamp(_ v: Int) -> Int { min(100, max(0, v)) }
    public static func clamp(_ v: Double) -> Int { v.isFinite ? clamp(Int(v.rounded())) : 0 }
    public static func unit(_ v: Double) -> Double { v.isFinite ? min(1, max(0, v)) : 0 }
    static func map(_ v: Double, _ lo: Double, _ hi: Double) -> Double { unit((v - lo) / (hi - lo)) }

    // MARK: components

    public static func lengthFit(durationMs: Int, platform: ViralPlatform) -> Int {
        let s = Double(durationMs) / 1000
        let l = platform.lengths
        let v: Double
        if s <= 0 { v = 0 }
        else if s < l.okMin { v = 20 + 50 * (s / l.okMin) }
        else if s < l.sweetLow { v = 70 + 30 * ((s - l.okMin) / max(l.sweetLow - l.okMin, 0.001)) }
        else if s <= l.sweetHigh { v = 100 }
        else if s <= l.okMax { v = 100 - 40 * ((s - l.sweetHigh) / max(l.okMax - l.sweetHigh, 0.001)) }
        else if s <= l.hardMax { v = 60 - 40 * ((s - l.okMax) / max(l.hardMax - l.okMax, 0.001)) }
        else { v = 10 }
        return clamp(v)
    }

    public static func aspectFit(_ aspect: Double) -> Int {
        guard aspect.isFinite, aspect > 0 else { return 60 }
        if aspect <= 0.62 { return 100 }      // 9:16
        if aspect <= 0.85 { return 85 }       // 4:5 / 3:4
        if aspect <= 1.05 { return 70 }       // square
        return 45                             // landscape
    }

    public static func hookScore(_ s: ViralSignals) -> Int {
        let audio = s.audio.map { $0.hookPunch * 100 } ?? 45
        let spoken: Double
        if let t = s.transcript {
            if !t.openingCategories.isEmpty { spoken = 100 }
            else if !t.openingText.isEmpty { spoken = 65 }
            else { spoken = 30 }
        } else { spoken = 50 }
        let face: Double = s.visual.map { $0.firstFrameFace ? 100 : 45 } ?? 50
        var v = 0.55 * audio + 0.25 * spoken + 0.20 * face
        if let t = s.transcript, let first = t.firstWordMs, first <= 1500, !t.openingCategories.isEmpty { v += 5 }
        return clamp(v)
    }

    public static func energyScore(_ s: ViralSignals) -> Int {
        guard let a = s.audio else { return 40 }
        let loud = map(a.meanDb, -40, -14)
        var v = 100 * (0.30 * loud + 0.35 * (1 - a.deadAirRatio) + 0.15 * map(a.peaksPerMinute, 0, 12) + 0.20 * a.pacingVariation)
        if let t = s.transcript, t.wordCount >= 3 {
            let wpm = t.wordsPerMinute
            let density = wpm >= 120 && wpm <= 200 ? 1.0 : (wpm < 120 ? map(wpm, 40, 120) : 1 - map(wpm, 200, 280) * 0.3)
            v = 0.8 * v + 20 * density
        }
        return clamp(v)
    }

    public static func visualScore(_ s: ViralSignals) -> Int {
        guard let v = s.visual else { return 50 }
        let bright = 1 - unit(abs(v.meanBrightness - 0.5) * 2.2 - 0.3)
        let x = 0.35 * v.facePresence + 0.20 * v.closeUpRatio + 0.20 * map(v.sceneChangesPerMinute, 0, 20) + 0.10 * v.motion + 0.15 * bright
        return clamp(100 * x)
    }

    public static func transcriptScore(_ s: ViralSignals) -> Int? {
        guard let t = s.transcript, t.wordCount >= 3 else { return nil }
        let distinct = Set(t.categories).count
        var v = 30.0 + 13.0 * Double(min(distinct, 4))
        if !t.openingCategories.isEmpty { v += 12 }
        if t.categories.contains(.curiosityGap) || t.categories.contains(.question) { v += 5 }
        return clamp(v)
    }

    public static func platformScores(_ s: ViralSignals, hook: Int, energy: Int, visual: Int, transcript: Int?) -> [PlatformScore] {
        let aspect = Double(aspectFit(s.aspect))
        let h = Double(hook), e = Double(energy), v = Double(visual)
        let story = Double(transcript ?? visual)
        return ViralPlatform.allCases.map { p in
            let len = Double(lengthFit(durationMs: s.durationMs, platform: p))
            let raw: Double
            switch p {
            case .tiktok: raw = 0.40 * len + 0.30 * h + 0.20 * e + 0.10 * aspect
            case .facebookReels: raw = 0.40 * len + 0.20 * h + 0.20 * e + 0.10 * story + 0.10 * aspect
            case .instagramReels: raw = 0.35 * len + 0.20 * h + 0.30 * v + 0.15 * aspect
            case .youtubeShorts: raw = 0.40 * len + 0.25 * h + 0.20 * e + 0.15 * aspect
            }
            return PlatformScore(platform: p, score: clamp(raw))
        }
    }

    /// Weighted overall score. Speech weight is shared out when there is no transcript.
    public static func overall(_ c: ViralComponents) -> Int {
        var parts: [(Double, Double)] = [(Double(c.hook), 0.28), (Double(c.energy), 0.22), (Double(c.visual), 0.18), (Double(c.length), 0.18)]
        if let t = c.transcript { parts.append((Double(t), 0.14)) }
        let w = parts.reduce(0) { $0 + $1.1 }
        return clamp(parts.reduce(0) { $0 + $1.0 * $1.1 } / w)
    }

    // MARK: full report

    public static func report(_ input: ViralClipInput) -> ViralReport {
        let s = input.signals
        let hook = hookScore(s), energy = energyScore(s), visual = visualScore(s), speech = transcriptScore(s)
        let length = ViralPlatform.allCases.map { lengthFit(durationMs: s.durationMs, platform: $0) }.max() ?? 0
        let comps = ViralComponents(hook: hook, energy: energy, visual: visual, transcript: speech, length: length)
        let platforms = platformScores(s, hook: hook, energy: energy, visual: visual, transcript: speech)
        var r = ViralReport(segmentID: input.segmentID, startMs: input.startMs, endMs: input.endMs, score: overall(comps),
                            platforms: platforms, components: comps, reasons: [], tips: [], hookTitle: "", caption: "", hashtags: [],
                            engine: .smart, transcriptExcerpt: s.transcript.map { String($0.text.prefix(400)) })
        r.reasons = ViralExplainer.reasons(signals: s, components: comps, report: r)
        r.tips = ViralExplainer.tips(signals: s, components: comps)
        let text = CaptionGenerator.generate(signals: s, best: r.bestPlatforms, seed: input.startMs / 1000)
        r.hookTitle = text.hookTitle; r.caption = text.caption; r.hashtags = text.hashtags
        return r
    }

    public static func analyze(_ inputs: [ViralClipInput], language: String = "en-US", notes: [String] = [], now: Date = Date()) -> ViralAnalysis {
        ViralAnalysis(reports: inputs.map(report), language: language, analyzedAt: now, engine: .smart, notes: notes)
    }
}

// MARK: - Sorting, filtering, picks

public enum ViralSorting {
    public static func sorted(_ segments: [Segment], analysis: ViralAnalysis?, mode: ViralSortMode) -> [Segment] {
        guard mode == .score, let a = analysis else { return segments }
        return segments.enumerated().sorted { x, y in
            let sx = a.report(for: x.element)?.score ?? -1, sy = a.report(for: y.element)?.score ?? -1
            return sx != sy ? sx > sy : x.offset < y.offset
        }.map { $0.element }
    }

    /// Only the splits marked Top Pick (score 85+).
    public static func topPicks(_ segments: [Segment], analysis: ViralAnalysis?) -> [Segment] {
        guard let a = analysis else { return [] }
        return segments.filter { a.report(for: $0)?.isTopPick == true }
    }

    /// What "Export Top Viral Picks" exports: every Top Pick (in video order); if there are none,
    /// the best (up to 3) Strong Performers; if none of those either, the single best analyzed split.
    public static func exportPicks(_ segments: [Segment], analysis: ViralAnalysis?) -> [Segment] {
        guard let a = analysis else { return [] }
        let top = topPicks(segments, analysis: a)
        if !top.isEmpty { return top }
        let ranked = sorted(segments, analysis: a, mode: .score).filter { a.report(for: $0) != nil }
        let strong = ranked.filter { (a.report(for: $0)?.score ?? 0) >= 70 }.prefix(3)
        let chosen = strong.isEmpty ? Array(ranked.prefix(1)) : Array(strong)
        let ids = Set(chosen.map { $0.id })
        return segments.filter { ids.contains($0.id) }
    }
}
