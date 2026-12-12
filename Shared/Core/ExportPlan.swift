import Foundation

public enum ExportPreset: String, Codable, Equatable, Sendable {
    case passthrough      // AVAssetExportPresetPassthrough: no re-encode, no quality loss
    case hevcHighest      // AVAssetExportPresetHEVCHighestQuality: keeps HDR sources HDR when it can
    case highest          // AVAssetExportPresetHighestQuality
    case hd1080           // AVAssetExportPreset1920x1080: last-resort fallback
}

public struct ExportPlan: Equatable, Sendable {
    /// True when nothing has to be drawn: the clip is cut without re-encoding.
    public var usesPassthrough: Bool
    /// Sound is kept unless the clip is muted (or the source has no audio at all).
    public var keepAudio: Bool
    public var applyCrop: Bool
    public var crop: Crop
    public var applyWatermark: Bool
    /// Presets to try in order; the exporter moves to the next one if an attempt fails or comes out silent.
    public var presets: [ExportPreset]
}

public enum ExportPlanner {
    /// Passthrough is only allowed when there is NO crop and NO watermark (and the user didn't ask for frame-exact cuts).
    public static func canPassthrough(crop: Crop, watermark: Watermark, exactCuts: Bool = false) -> Bool {
        crop.isOriginal && !watermark.isActive && !exactCuts
    }

    public static func plan(segment: Segment, defaultCrop: Crop, watermark: Watermark,
                            sourceHasAudio: Bool, isHDR: Bool, exactCuts: Bool = false) -> ExportPlan {
        let crop = segment.crop ?? defaultCrop
        let pass = canPassthrough(crop: crop, watermark: watermark, exactCuts: exactCuts)
        var presets: [ExportPreset]
        if pass {
            presets = [.passthrough, .highest, .hd1080]
        } else if isHDR {
            presets = [.hevcHighest, .highest, .hd1080]
        } else {
            presets = [.highest, .hd1080]
        }
        return ExportPlan(usesPassthrough: pass,
                          keepAudio: sourceHasAudio && !segment.isMuted,
                          applyCrop: !crop.isOriginal,
                          crop: crop,
                          applyWatermark: watermark.isActive,
                          presets: presets)
    }
}

public enum FileNaming {
    /// Safe file name stem: no path separators or characters iOS/Files dislike.
    public static func sanitize(_ raw: String, maxLength: Int = 60) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\u{0}").union(.controlCharacters).union(.newlines)
        var s = raw.unicodeScalars.map { bad.contains($0) ? "_" : String($0) }.joined()
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: " ._"))
        if s.count > maxLength { s = String(s.prefix(maxLength)).trimmingCharacters(in: CharacterSet(charactersIn: " ._")) }
        return s.isEmpty ? "Clip" : s
    }

    /// `My Video_03_Part 3.mov`: the number is padded to the width of the total (at least 2 digits).
    public static func outputName(projectName: String, index: Int, total: Int, segmentName: String, ext: String) -> String {
        let width = max(2, String(max(total, 1)).count)
        var num = String(index)
        if num.count < width { num = String(repeating: "0", count: width - num.count) + num }
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        return "\(sanitize(projectName, maxLength: 40))_\(num)_\(sanitize(segmentName, maxLength: 40)).\(cleanExt.isEmpty ? "mov" : cleanExt)"
    }
}

public enum ByteFormat {
    public static func string(_ bytes: Int64) -> String {
        let b = Double(max(bytes, 0))
        if b < 1024 { return "\(Int(b)) B" }
        let units = ["KB", "MB", "GB", "TB"]
        var v = b / 1024
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        let rounded = (v * 10).rounded() / 10
        return "\(rounded) \(units[i])"
    }
}
