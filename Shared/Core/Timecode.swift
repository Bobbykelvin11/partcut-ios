import Foundation

/// `HH:MM:SS.mmm` formatting and parsing. All times in PartCut are whole milliseconds (Int) so split
/// boundaries are exact and never suffer floating point drift.
public enum Timecode {
    static func pad(_ value: Int, _ width: Int) -> String {
        let s = String(value)
        return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
    }

    /// `00:00:00.000`. Negative values are clamped to zero. Hours may exceed two digits.
    public static func format(ms: Int) -> String {
        let t = max(0, ms)
        let h = t / 3_600_000
        let m = (t / 60_000) % 60
        let s = (t / 1000) % 60
        let f = t % 1000
        return "\(pad(h, 2)):\(pad(m, 2)):\(pad(s, 2)).\(pad(f, 3))"
    }

    /// Short label for UI chips: `0:07`, `12:05`, `1:02:03`.
    public static func short(ms: Int) -> String {
        let t = max(0, ms) / 1000
        let h = t / 3600
        let m = (t / 60) % 60
        let s = t % 60
        if h > 0 { return "\(h):\(pad(m, 2)):\(pad(s, 2))" }
        return "\(m):\(pad(s, 2))"
    }

    /// Duration label with tenths: `7.5s`, `1m 05.0s`, `1h 02m 03s`.
    public static func spoken(ms: Int) -> String {
        let t = max(0, ms)
        let h = t / 3_600_000
        let m = (t / 60_000) % 60
        let s = Double(t % 60_000) / 1000.0
        let tenths = Int((s * 10).rounded(.down))
        let sText = "\(tenths / 10).\(tenths % 10)"
        if h > 0 { return "\(h)h \(pad(m, 2))m \(Int(s))s" }
        if m > 0 { return "\(m)m \(tenths < 100 ? "0" : "")\(sText)s" }
        return "\(sText)s"
    }

    /// Parses `HH:MM:SS.mmm`, `MM:SS.mmm`, `SS.mmm` or plain `SS`. A comma works as the decimal point.
    /// Fraction digits: 1 to 3 (`.5` = 500 ms). Minutes/seconds must be below 60 when a higher unit is present.
    public static func parse(_ text: String) -> Int? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard !s.isEmpty else { return nil }
        var main = s
        var frac = ""
        if let dot = s.firstIndex(of: ".") {
            main = String(s[..<dot])
            frac = String(s[s.index(after: dot)...])
            guard !frac.isEmpty, frac.count <= 3, frac.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        }
        let parts = main.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 7, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            nums.append(n)
        }
        var h = 0, m = 0, sec = 0
        switch nums.count {
        case 1: sec = nums[0]
        case 2: m = nums[0]; sec = nums[1]
        default: h = nums[0]; m = nums[1]; sec = nums[2]
        }
        if nums.count >= 2 && sec >= 60 { return nil }
        if nums.count == 3 && m >= 60 { return nil }
        let fracMs = frac.isEmpty ? 0 : (Int(frac + String(repeating: "0", count: 3 - frac.count)) ?? 0)
        return ((h * 60 + m) * 60 + sec) * 1000 + fracMs
    }
}
