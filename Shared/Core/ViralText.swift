import Foundation

/// Finds viral hook patterns in spoken words (works for English and common Nigerian Pidgin reactions).
public enum HookDetector {
    static let questionStarts = ["what", "why", "how", "who", "did you", "have you", "do you", "would you", "can you", "is it", "are you", "where", "when"]
    static let phrases: [HookCategory: [String]] = [
        .boldClaim: ["nobody", "no one", "never", "the best", "the worst", "biggest", "secret", "the truth", "the only", "guaranteed", "100%",
                     "everyone", "proven", "insane", "crazy", "million", "richest", "number one", "don't do this", "stop doing"],
        .curiosityGap: ["wait for it", "watch till the end", "watch to the end", "you won't believe", "you will not believe", "here's why",
                        "here is why", "this is why", "what happened next", "i didn't expect", "the reason", "nobody tells you",
                        "let me tell you", "guess what", "plot twist", "but then", "until", "you need to see", "look at this", "check this"],
        .emotional: ["love", "hate", "cry", "crying", "shocked", "omg", "oh my god", "wow", "scared", "angry", "funny", "laugh",
                     "heartbreak", "jesus", "chai", "wahala", "abeg", "haba", "omo", "god abeg", "e shock me", "na wa", "can't believe"],
        .story: ["so i", "one day", "story time", "storytime", "when i was", "last week", "last night", "yesterday", "this happened",
                 "finally", "turns out", "that's when", "and then", "i remember"],
        .callToAction: ["follow", "subscribe", "comment", "share", "like this", "link in bio", "tag someone", "save this", "drop a",
                        "let me know", "hit the"],
    ]

    public static func normalize(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
    }

    static func words(_ s: String) -> [String] {
        normalize(s).split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "%") }).map(String.init)
    }

    /// Hook categories found in a piece of text, in a fixed order.
    public static func categories(in text: String) -> [HookCategory] {
        let t = " " + words(text).joined(separator: " ") + " "
        let raw = normalize(text)
        var out: [HookCategory] = []
        let ws = words(text)
        let starts = ws.prefix(3).joined(separator: " ")
        if raw.contains("?") || questionStarts.contains(where: { starts.hasPrefix($0 + " ") || starts == $0 }) { out.append(.question) }
        for cat in [HookCategory.boldClaim, .curiosityGap, .emotional, .story, .callToAction] {
            if let list = phrases[cat], list.contains(where: { p in
                let key = " " + words(p).joined(separator: " ") + " "
                return p.contains("%") ? raw.contains(p) : t.contains(key)
            }) { out.append(cat) }
        }
        if ws.contains(where: { $0.contains(where: { $0.isNumber }) }) { out.append(.number) }
        return out
    }

    /// Builds transcript signals. wordTimesMs: start time of each word (same count as words) if the recognizer gave them.
    public static func analyze(text: String, wordTimesMs: [Int]? = nil, durationMs: Int, openingMs: Int = 3000) -> TranscriptSignals {
        let ws = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let opening: String
        if let times = wordTimesMs, times.count == ws.count, !ws.isEmpty {
            opening = zip(ws, times).filter { $0.1 < openingMs }.map { $0.0 }.joined(separator: " ")
        } else {
            opening = ws.prefix(8).joined(separator: " ")
        }
        let minutes = max(Double(durationMs) / 60000, 1.0 / 60)
        return TranscriptSignals(text: text, wordCount: ws.count, wordsPerMinute: Double(ws.count) / minutes,
                                 categories: categories(in: text), openingCategories: opening.isEmpty ? [] : categories(in: opening),
                                 openingText: opening, firstWordMs: wordTimesMs?.first)
    }

    static let stopwords: Set<String> = ["about", "after", "again", "being", "could", "doing", "every", "first", "going", "gonna",
        "great", "their", "there", "these", "thing", "things", "think", "those", "through", "today", "where", "which", "while",
        "would", "should", "really", "people", "because", "before", "little", "right", "still", "something", "always", "never",
        "other", "another", "maybe", "wanna", "until", "watch", "video", "actually", "everyone", "nobody", "believe", "follow",
        "subscribe", "comment", "share", "what's", "that's", "there's", "don't", "can't", "won't", "didn't", "doesn't", "isn't",
        "let's", "you're", "we're", "they're", "i'm"]

    /// Most frequent meaningful words (5+ letters), best first, for hashtags.
    public static func keywords(in text: String, limit: Int = 3) -> [String] {
        var counts: [String: Int] = [:]
        var firstSeen: [String: Int] = [:]
        for (i, w) in words(text).enumerated() where w.count >= 5 && w.allSatisfy({ $0.isLetter }) && !stopwords.contains(w) {
            counts[w, default: 0] += 1
            if firstSeen[w] == nil { firstSeen[w] = i }
        }
        return counts.keys.sorted { a, b in
            counts[a]! != counts[b]! ? counts[a]! > counts[b]! : firstSeen[a]! < firstSeen[b]!
        }.prefix(limit).map { $0 }
    }
}

/// Plain-English "why it can blow up" bullets and improvement tips.
public enum ViralExplainer {
    static func pct(_ v: Double) -> Int { Int((v * 100).rounded()) }

    static func joinNames(_ ps: [ViralPlatform]) -> String {
        let names = ps.map { $0.title }
        if names.count <= 1 { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " & " + names.last!
    }

    public static func reasons(signals s: ViralSignals, components c: ViralComponents, report r: ViralReport) -> [String] {
        var out: [(Int, String)] = []
        let secs = Int((Double(s.durationMs) / 1000).rounded())
        if c.hook >= 70 {
            if let t = s.transcript, !t.openingCategories.isEmpty {
                let at = max(1, Int(ceil(Double(t.firstWordMs ?? 2000) / 1000)) + 1)
                out.append((c.hook + 5, "Strong \(min(at, 3))-second spoken hook (\(t.openingCategories.first!.title))"))
            } else {
                out.append((c.hook, "Punchy opening \u{2014} the sound hits in the first 3 seconds"))
            }
        }
        if let a = s.audio, c.energy >= 65 {
            if a.deadAirRatio < 0.03 { out.append((c.energy + 3, "High energy & zero dead air")) }
            else if a.deadAirRatio < 0.12 { out.append((c.energy, "High energy with almost no dead air")) }
            if a.peaksPerMinute >= 4 { out.append((c.energy - 2, "\(Int(a.peaksPerMinute.rounded())) reaction / laugh peaks per minute keep people watching")) }
        }
        let perfect = ViralPlatform.allCases.filter { ViralAnalyzer.lengthFit(durationMs: s.durationMs, platform: $0) >= 100 }
        if !perfect.isEmpty { out.append((90, "Ideal \(secs)s length for \(joinNames(Array(perfect.prefix(2))))")) }
        if let v = s.visual {
            if v.facePresence >= 0.6 {
                out.append((Int(70 + 25 * v.facePresence), "Face on screen \(pct(v.facePresence))% of the time\(v.closeUpRatio >= 0.4 ? " with close-ups" : "")"))
            }
            if v.sceneChangesPerMinute >= 8 { out.append((80, "Fast visual pace: \(Int(v.sceneChangesPerMinute.rounded())) scene changes per minute")) }
        }
        if let t = s.transcript {
            let cats = t.categories.filter { $0 != .number && $0 != .callToAction }
            if !cats.isEmpty, (c.transcript ?? 0) >= 55 {
                out.append((c.transcript ?? 60, "Viral talk pattern: " + cats.prefix(2).map { $0.title }.joined(separator: " + ")))
            }
        }
        if ViralAnalyzer.aspectFit(s.aspect) >= 100 { out.append((60, "Full-screen 9:16 framing")) }
        var seen = Set<String>()
        var result = out.sorted { $0.0 > $1.0 }.map { $0.1 }.filter { seen.insert($0).inserted }
        if result.count < 2 {
            let best = r.bestPlatforms.first ?? .tiktok
            for fallback in ["Clean \(secs)s clip ready for \(best.title)", "Easy to rewatch \u{2014} short and self-contained"] where result.count < 2 && !result.contains(fallback) {
                result.append(fallback)
            }
        }
        return Array(result.prefix(3))
    }

    public static func tips(signals s: ViralSignals, components c: ViralComponents) -> [String] {
        var out: [String] = []
        if let a = s.audio, a.silentStart { out.append("Cut the quiet first second so the hook lands instantly") }
        if s.durationMs > 60_000 { out.append("Trim to under 60s for YouTube Shorts & Instagram Reels") }
        if s.durationMs < 5_000 { out.append("A bit short \u{2014} 7 to 30 seconds usually travels further") }
        if let a = s.audio, a.deadAirRatio >= 0.2 { out.append("Trim the pauses \u{2014} about \(pct(a.deadAirRatio))% is dead air") }
        if let v = s.visual, v.facePresence < 0.25 { out.append("Show a face or reaction early to hold attention") }
        if ViralAnalyzer.aspectFit(s.aspect) < 70 { out.append("Use Style \u{2192} 9:16 crop so it fills the phone screen") }
        if let t = s.transcript, t.wordCount >= 3, t.openingCategories.isEmpty { out.append("Open with a question or bold line in the first 3 seconds") }
        return Array(out.prefix(2))
    }
}

/// Hook title, post caption and hashtags for a split.
public enum CaptionGenerator {
    public struct Output: Equatable, Sendable {
        public var hookTitle: String
        public var caption: String
        public var hashtags: [String]
    }

    static let templates: [HookCategory: [String]] = [
        .question: ["Can you guess what happens next? \u{1F440}", "Would you do this? \u{1F914}"],
        .boldClaim: ["Nobody talks about this \u{1F525}", "You need to hear this \u{1F525}"],
        .curiosityGap: ["Wait for the ending \u{1F440}", "Watch till the end \u{1F440}"],
        .emotional: ["This one got me \u{1F602}", "I wasn't ready for this \u{1F62D}"],
        .story: ["Story time \u{1F3AC}", "How it really happened \u{1F3AC}"],
    ]
    static let generic = ["Watch this till the end \u{1F440}", "You have to see this \u{1F525}", "This is the part everyone replays \u{1F501}"]

    /// The first spoken sentence, if it makes a good title (3-12 words).
    public static func spokenTitle(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var sentence = ""
        for ch in trimmed {
            sentence.append(ch)
            if ".?!".contains(ch) { break }
        }
        sentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        let count = sentence.split(separator: " ").count
        guard count >= 3, count <= 12 else { return nil }
        if sentence.hasSuffix(".") { sentence.removeLast() }
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
    }

    public static func hashtag(_ word: String) -> String? {
        let clean = word.lowercased().filter { $0.isLetter || $0.isNumber }
        return clean.isEmpty ? nil : "#" + clean
    }

    public static func generate(signals s: ViralSignals, best: [ViralPlatform], seed: Int = 0) -> Output {
        let platforms = best.isEmpty ? [ViralPlatform.tiktok] : best
        var title: String
        let cats = s.transcript?.categories ?? []
        if let t = s.transcript, let spoken = spokenTitle(t.text), !t.openingCategories.isEmpty || cats.contains(.question) {
            title = spoken
        } else if let cat = [HookCategory.curiosityGap, .question, .boldClaim, .emotional, .story].first(where: { cats.contains($0) }),
                  let list = templates[cat] {
            title = list[abs(seed) % list.count]
        } else if let a = s.audio, a.peaksPerMinute >= 4 {
            title = templates[.emotional]![abs(seed) % 2]
        } else {
            title = generic[abs(seed) % generic.count]
        }
        if title.count > 70 { title = String(title.prefix(67)) + "\u{2026}" }
        let caption = title + " " + platforms[0].callToAction
        var tags: [String] = []
        for p in platforms.prefix(2) { for h in p.hashtags where !tags.contains(h) { tags.append(h) } }
        tags = Array(tags.prefix(5))
        if let t = s.transcript {
            for k in HookDetector.keywords(in: t.text) { if let h = hashtag(k), !tags.contains(h) { tags.append(h) } }
        }
        return Output(hookTitle: title, caption: caption, hashtags: Array(tags.prefix(8)))
    }
}
