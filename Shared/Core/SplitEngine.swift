import Foundation

/// What to do with the last, shorter-than-interval piece when splitting by a fixed time interval.
public enum RemainderPolicy: String, Codable, CaseIterable, Sendable {
    /// Always keep the leftover as its own (shorter) final clip.
    case keep
    /// If the leftover is shorter than half the interval, fold it into the previous clip; otherwise keep it.
    case merge
}

public enum SplitEngine {
    public static let maxParts = 100
    public static let maxSegments = 500

    public static func defaultName(_ index: Int) -> String { "Part \(index)" }

    /// True for names PartCut generated itself (`Part 3`), which may be renumbered after edits.
    public static func isDefaultName(_ name: String) -> Bool {
        guard name.hasPrefix("Part ") else { return false }
        let rest = name.dropFirst(5)
        return !rest.isEmpty && rest.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// Splits [0, durationMs) into `parts` clips with exact integer boundaries: boundary(i) = i * duration / parts.
    /// No gaps, no overlaps, and the clips always add up to exactly the video length.
    public static func splitByParts(durationMs: Int, parts: Int) -> [Segment] {
        guard durationMs > 0 else { return [] }
        let n = max(1, min(parts, maxParts, durationMs))
        var out: [Segment] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let start = Int((Int64(i) * Int64(durationMs)) / Int64(n))
            let end = Int((Int64(i + 1) * Int64(durationMs)) / Int64(n))
            out.append(Segment(name: defaultName(i + 1), startMs: start, endMs: end))
        }
        return out
    }

    /// Sequential clips of `intervalMs`, starting at `rangeStartMs` (0 by default) up to `rangeEndMs` (the end by default).
    public static func splitByInterval(durationMs: Int, intervalMs: Int, remainder: RemainderPolicy,
                                       rangeStartMs: Int = 0, rangeEndMs: Int? = nil) -> [Segment] {
        let lo = max(0, rangeStartMs)
        let hi = min(durationMs, rangeEndMs ?? durationMs)
        guard hi > lo, intervalMs > 0 else { return [] }
        let interval = max(intervalMs, SegmentRules.minLengthMs)
        var bounds: [(Int, Int)] = []
        var cursor = lo
        while cursor < hi && bounds.count < maxSegments {
            let end = min(cursor + interval, hi)
            bounds.append((cursor, end))
            cursor = end
        }
        if remainder == .merge, bounds.count >= 2, let last = bounds.last, last.1 - last.0 < interval / 2 {
            bounds.removeLast()
            let prev = bounds.removeLast()
            bounds.append((prev.0, last.1))
        }
        return bounds.enumerated().map { Segment(name: defaultName($0.offset + 1), startMs: $0.element.0, endMs: $0.element.1) }
    }

    public struct SplitOutcome: Equatable, Sendable {
        public var segments: [Segment]
        public var selectedID: UUID
    }

    /// Cuts the clip under the playhead in two. `nil` if the playhead isn't at least `minLengthMs` inside a clip.
    /// `preferring` picks which clip to cut when several overlap the playhead.
    public static func splitAtPlayhead(_ segments: [Segment], atMs: Int, preferring: UUID? = nil,
                                       minLengthMs: Int = SegmentRules.minLengthMs) -> SplitOutcome? {
        func contains(_ s: Segment) -> Bool { atMs - s.startMs >= minLengthMs && s.endMs - atMs >= minLengthMs }
        var index: Int?
        if let p = preferring, let i = segments.firstIndex(where: { $0.id == p }), contains(segments[i]) { index = i }
        if index == nil { index = segments.firstIndex(where: contains) }
        guard let i = index else { return nil }
        var out = segments
        let original = out[i]
        var first = original
        first.endMs = atMs
        var second = original
        second.id = UUID()
        second.startMs = atMs
        if !isDefaultName(original.name) { second.name = original.name + " (2)" }
        out[i] = first
        out.insert(second, at: i + 1)
        return SplitOutcome(segments: renumberDefaultNames(out), selectedID: second.id)
    }

    /// Adds a manual clip of `lengthMs` starting at `startMs` (clamped inside the video).
    public static func addSegment(_ segments: [Segment], startMs: Int, lengthMs: Int, durationMs: Int) -> SplitOutcome? {
        guard durationMs >= SegmentRules.minLengthMs else { return nil }
        let raw = Segment(name: defaultName(segments.count + 1), startMs: startMs, endMs: startMs + max(lengthMs, SegmentRules.minLengthMs))
        var s = SegmentRules.clamp(raw, durationMs: durationMs)
        if s.endMs - s.startMs < min(lengthMs, durationMs) {   // playhead was near the end: slide the clip back
            s.endMs = durationMs
            s.startMs = max(0, durationMs - min(lengthMs, durationMs))
        }
        return SplitOutcome(segments: renumberDefaultNames(segments + [s]), selectedID: s.id)
    }

    /// Renames clips called `Part N` so they read 1...N in list order. Custom names are untouched.
    public static func renumberDefaultNames(_ segments: [Segment]) -> [Segment] {
        var out = segments
        for (i, s) in segments.enumerated() where isDefaultName(s.name) { out[i].name = defaultName(i + 1) }
        return out
    }

    public static func sortedByStart(_ segments: [Segment]) -> [Segment] {
        segments.enumerated().sorted { a, b in
            a.element.startMs != b.element.startMs ? a.element.startMs < b.element.startMs : a.offset < b.offset
        }.map { $0.element }
    }

    /// Moves one clip up or down the list.
    public static func move(_ segments: [Segment], id: UUID, by delta: Int) -> [Segment] {
        guard let i = segments.firstIndex(where: { $0.id == id }) else { return segments }
        let j = min(max(i + delta, 0), segments.count - 1)
        guard j != i else { return segments }
        var out = segments
        let item = out.remove(at: i)
        out.insert(item, at: j)
        return renumberDefaultNames(out)
    }

    public static func delete(_ segments: [Segment], id: UUID) -> [Segment] {
        renumberDefaultNames(segments.filter { $0.id != id })
    }

    public static func totalDurationMs(_ segments: [Segment], onlyEnabled: Bool = false) -> Int {
        segments.filter { !onlyEnabled || $0.isEnabled }.reduce(0) { $0 + max(0, $1.durationMs) }
    }

    /// True when the clips touch end to start from 0 to `durationMs` with no gap and no overlap.
    public static func coversExactly(_ segments: [Segment], durationMs: Int) -> Bool {
        let sorted = sortedByStart(segments)
        guard let first = sorted.first, first.startMs == 0 else { return false }
        var cursor = 0
        for s in sorted {
            if s.startMs != cursor { return false }
            cursor = s.endMs
        }
        return cursor == durationMs
    }

    /// Applies "mute all" / "unmute all".
    public static func setMuted(_ segments: [Segment], muted: Bool) -> [Segment] {
        segments.map { var s = $0; s.isMuted = muted; return s }
    }
}
