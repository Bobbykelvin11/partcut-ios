import Foundation

/// One clip that will be exported: [startMs, endMs) of the source video.
public struct Segment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var startMs: Int
    public var endMs: Int
    /// Unchecked segments are skipped by "Export All".
    public var isEnabled: Bool
    /// When true the exported clip has no audio track. Default false: sound is always kept.
    public var isMuted: Bool
    /// Per-clip framing. `nil` follows the project's default crop.
    public var crop: Crop?

    public init(id: UUID = UUID(), name: String, startMs: Int, endMs: Int,
                isEnabled: Bool = true, isMuted: Bool = false, crop: Crop? = nil) {
        self.id = id
        self.name = name
        self.startMs = startMs
        self.endMs = endMs
        self.isEnabled = isEnabled
        self.isMuted = isMuted
        self.crop = crop
    }

    public var durationMs: Int { endMs - startMs }

    private enum CodingKeys: String, CodingKey { case id, name, startMs, endMs, isEnabled, isMuted, crop }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Part"
        startMs = try c.decode(Int.self, forKey: .startMs)
        endMs = try c.decode(Int.self, forKey: .endMs)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        isMuted = try c.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        crop = try c.decodeIfPresent(Crop.self, forKey: .crop)
    }
}

public enum SegmentIssue: Equatable, Sendable {
    case startNegative
    case endBeyondDuration
    case startNotBeforeEnd
    case tooShort
}

public enum SegmentRules {
    /// The shortest clip PartCut will create (avoids zero-length / unplayable exports).
    public static let minLengthMs = 100

    public static func issues(for s: Segment, durationMs: Int, minLengthMs: Int = SegmentRules.minLengthMs) -> [SegmentIssue] {
        var out: [SegmentIssue] = []
        if s.startMs < 0 { out.append(.startNegative) }
        if s.endMs > durationMs { out.append(.endBeyondDuration) }
        if s.endMs <= s.startMs { out.append(.startNotBeforeEnd) } else if s.durationMs < minLengthMs { out.append(.tooShort) }
        return out
    }

    public static func message(for issue: SegmentIssue, durationMs: Int) -> String {
        switch issue {
        case .startNegative: return "Start can't be before 00:00:00.000."
        case .endBeyondDuration: return "End is past the end of the video (\(Timecode.format(ms: durationMs)))."
        case .startNotBeforeEnd: return "Start must be before end."
        case .tooShort: return "A clip must be at least \(minLengthMs) ms long."
        }
    }

    /// Forces a segment to be valid: inside [0, duration] and at least `minLengthMs` long.
    public static func clamp(_ s: Segment, durationMs: Int, minLengthMs: Int = SegmentRules.minLengthMs) -> Segment {
        var out = s
        let dur = max(durationMs, 0)
        let minLen = min(minLengthMs, max(dur, 0))
        var start = min(max(s.startMs, 0), max(dur - minLen, 0))
        var end = min(max(s.endMs, start + minLen), dur)
        if end - start < minLen { start = max(end - minLen, 0); end = min(start + minLen, dur) }
        out.startMs = start
        out.endMs = end
        return out
    }
}

/// Live validation for the "type exact start / end" editor.
public struct TimecodeValidation: Equatable, Sendable {
    public var startMs: Int?
    public var endMs: Int?
    public var durationMs: Int?
    public var error: String?
    public var isValid: Bool { error == nil && startMs != nil && endMs != nil }
}

public enum TimecodeEditing {
    public static func validate(startText: String, endText: String, videoDurationMs: Int) -> TimecodeValidation {
        guard let s = Timecode.parse(startText) else {
            return TimecodeValidation(startMs: nil, endMs: Timecode.parse(endText), durationMs: nil, error: "Start isn't a valid time. Use HH:MM:SS.mmm (for example 00:01:30.250).")
        }
        guard let e = Timecode.parse(endText) else {
            return TimecodeValidation(startMs: s, endMs: nil, durationMs: nil, error: "End isn't a valid time. Use HH:MM:SS.mmm (for example 00:01:45.000).")
        }
        let probe = Segment(name: "", startMs: s, endMs: e)
        if let issue = SegmentRules.issues(for: probe, durationMs: videoDurationMs).first {
            return TimecodeValidation(startMs: s, endMs: e, durationMs: e - s > 0 ? e - s : nil, error: SegmentRules.message(for: issue, durationMs: videoDurationMs))
        }
        return TimecodeValidation(startMs: s, endMs: e, durationMs: e - s, error: nil)
    }
}
