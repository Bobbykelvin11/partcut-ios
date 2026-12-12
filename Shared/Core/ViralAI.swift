import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends one HTTP request. The app uses URLSession; tests use a mock (no real network in tests).
public protocol ViralHTTPClient: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

public enum ViralAIError: LocalizedError, Equatable {
    case unavailable(String)
    case http(Int)
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .unavailable(let why): return why
        case .http(let code):
            if code == 401 || code == 403 { return "The Groq key was rejected (HTTP \(code)). Check it in Settings." }
            if code == 429 { return "Groq's free limit was hit for now (HTTP 429)." }
            return "The AI service answered with HTTP \(code)."
        case .badResponse: return "The AI answer couldn't be read."
        }
    }
}

/// A language model that can add reasoning on top of the Smart Scorer (Apple Intelligence or Groq).
public protocol ViralReasoner: Sendable {
    var engine: ViralEngine { get }
    func complete(system: String, user: String) async throws -> String
}

/// What the AI may change: a small score nudge plus better words.
public struct ViralAIRefinement: Equatable, Sendable {
    public var index: Int
    public var adjust: Int
    public var reasons: [String]
    public var hookTitle: String?
    public var caption: String?
    public var hashtags: [String]
}

public enum ViralAI {
    public static let maxAdjust = 10

    public static let system = """
    You are a short-form video growth expert for TikTok, Facebook Reels, Instagram Reels and YouTube Shorts. \
    You get measured signals and a draft score for each split of one video. Judge which splits can blow up. \
    Reply with JSON only: {"clips":[{"id":1,"adjust":0,"reasons":["...","..."],"hookTitle":"...","caption":"...","hashtags":["#..."]}]}. \
    "adjust" is an integer from -10 to 10 added to the draft score. Give 2-3 short, concrete reasons (max 12 words each) \
    that mention the real signals. hookTitle max 8 words. caption max 25 words in clean, natural English. 4-8 hashtags.
    """

    /// The user prompt: one compact block per split (transcripts are cut short to fit small on-device models).
    public static func user(_ reports: [ViralReport], signals: [ViralSignals], maxWords: Int = 60) -> String {
        var lines: [String] = []
        for (i, r) in reports.enumerated() {
            let s = i < signals.count ? signals[i] : nil
            var l = "id \(i + 1): \(Int((Double(r.endMs - r.startMs) / 1000).rounded()))s, draft \(r.score), hook \(r.components.hook), energy \(r.components.energy), visual \(r.components.visual)"
            if let t = r.components.transcript { l += ", speech \(t)" }
            l += ", best " + r.bestPlatforms.map { $0.title }.joined(separator: "/")
            if let a = s?.audio { l += String(format: ", dead air %.0f%%, peaks/min %.1f", a.deadAirRatio * 100, a.peaksPerMinute) }
            if let v = s?.visual { l += String(format: ", faces %.0f%%, cuts/min %.1f", v.facePresence * 100, v.sceneChangesPerMinute) }
            if let t = s?.transcript, !t.text.isEmpty {
                let words = t.text.split(separator: " ").prefix(maxWords).joined(separator: " ")
                l += "\n  said: \"" + words.replacingOccurrences(of: "\"", with: "'") + "\""
            }
            lines.append(l)
        }
        return "Splits:\n" + lines.joined(separator: "\n")
    }

    /// Pulls the JSON object out of a model answer (handles code fences and chatter around it).
    public static func jsonObject(_ text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        let slice = String(text[start...end])
        return (try? JSONSerialization.jsonObject(with: Data(slice.utf8))) as? [String: Any]
    }

    public static func parse(_ text: String, count: Int) -> [ViralAIRefinement]? {
        guard let obj = jsonObject(text), let clips = obj["clips"] as? [[String: Any]] else { return nil }
        var out: [ViralAIRefinement] = []
        for c in clips {
            let idValue: Int?
            if let i = c["id"] as? Int { idValue = i } else if let s = c["id"] as? String { idValue = Int(s.filter { $0.isNumber }) } else { idValue = nil }
            guard let id = idValue, id >= 1, id <= count else { continue }
            let adjRaw = (c["adjust"] as? Int) ?? Int((c["adjust"] as? Double) ?? 0)
            let reasons = ((c["reasons"] as? [String]) ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map { String($0.prefix(110)) }
            let hook = (c["hookTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let caption = (c["caption"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let tags = ((c["hashtags"] as? [String]) ?? []).compactMap { CaptionGenerator.hashtag($0) }
            out.append(ViralAIRefinement(index: id - 1, adjust: min(maxAdjust, max(-maxAdjust, adjRaw)), reasons: Array(reasons.prefix(3)),
                                         hookTitle: (hook?.isEmpty ?? true) ? nil : String(hook!.prefix(80)),
                                         caption: (caption?.isEmpty ?? true) ? nil : String(caption!.prefix(300)),
                                         hashtags: Array(tags.prefix(8))))
        }
        return out.isEmpty ? nil : out
    }

    /// Applies refinements: score nudged at most +-10 (tier / Top Pick follow), words replaced only when the AI gave usable ones.
    public static func apply(_ refinements: [ViralAIRefinement], to reports: [ViralReport], engine: ViralEngine) -> [ViralReport] {
        var out = reports
        for f in refinements where f.index >= 0 && f.index < out.count {
            var r = out[f.index]
            r.setScore(r.score + f.adjust)
            if f.reasons.count >= 2 { r.reasons = f.reasons }
            if let h = f.hookTitle { r.hookTitle = h }
            if let c = f.caption { r.caption = c }
            if f.hashtags.count >= 3 { r.hashtags = f.hashtags }
            r.engine = engine
            out[f.index] = r
        }
        return out
    }

    /// Runs one reasoner over the Smart Scorer's analysis. Throws if the model fails; the caller then keeps the offline result.
    public static func refine(_ analysis: ViralAnalysis, signals: [ViralSignals], with reasoner: ViralReasoner, batch: Int = 8) async throws -> ViralAnalysis {
        var reports = analysis.reports
        var start = 0
        var applied = 0
        while start < reports.count {
            let end = min(reports.count, start + batch)
            let chunk = Array(reports[start..<end])
            let sig = Array(signals[min(start, signals.count)..<min(end, signals.count)])
            let answer = try await reasoner.complete(system: system, user: user(chunk, signals: sig))
            guard let refs = parse(answer, count: chunk.count) else { throw ViralAIError.badResponse }
            let updated = apply(refs, to: chunk, engine: reasoner.engine)
            reports.replaceSubrange(start..<end, with: updated)
            applied += refs.count
            start = end
        }
        guard applied > 0 else { throw ViralAIError.badResponse }
        var out = analysis
        out.reports = reports
        out.engine = reasoner.engine
        return out
    }
}

/// Tier 2: Groq's free API with the user's own key (kept in the iPhone Keychain, never in the app or repo).
public struct GroqViralReasoner: ViralReasoner {
    public static let endpoint = URL(string: "https://api.groq.com/openai/v1/chat/completions")!
    public static let models = ["llama-3.3-70b-versatile", "llama-3.1-8b-instant"]

    public let engine = ViralEngine.groq
    let apiKey: String
    let client: ViralHTTPClient
    let models: [String]

    public init(apiKey: String, client: ViralHTTPClient, models: [String] = GroqViralReasoner.models) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.client = client
        self.models = models
    }

    public static func isPlausibleKey(_ key: String?) -> Bool {
        guard let k = key?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return k.hasPrefix("gsk_") && k.count >= 20 && !k.contains(" ")
    }

    public static func makeRequest(model: String, system: String, user: String, apiKey: String) throws -> URLRequest {
        var r = URLRequest(url: endpoint)
        r.httpMethod = "POST"
        r.timeoutInterval = 45
        r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            "temperature": 0.4,
            "max_tokens": 2000,
            "response_format": ["type": "json_object"],
        ]
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    public static func content(from data: Data) throws -> String {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else { throw ViralAIError.badResponse }
        return content
    }

    public func complete(system: String, user: String) async throws -> String {
        guard Self.isPlausibleKey(apiKey) else { throw ViralAIError.unavailable("No Groq key saved") }
        var last: Error = ViralAIError.badResponse
        for model in models {
            do {
                let (data, code) = try await client.send(try Self.makeRequest(model: model, system: system, user: user, apiKey: apiKey))
                guard code == 200 else { throw ViralAIError.http(code) }
                return try Self.content(from: data)
            } catch ViralAIError.http(let code) where code == 401 || code == 403 {
                throw ViralAIError.http(code)
            } catch {
                last = error
            }
        }
        throw last
    }
}
