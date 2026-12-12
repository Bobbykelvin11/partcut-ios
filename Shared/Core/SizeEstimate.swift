import Foundation

/// Estimated output size of one clip, shown on every split card and updated live when splits change.
public struct SizeEstimate: Equatable, Sendable {
    public var bytes: Int64
    /// False when the clip is cut without re-encoding (passthrough): the number is then very close to the real size.
    public var isApproximate: Bool

    public var label: String { (isApproximate ? "~" : "≈") + ByteFormat.string(bytes) }
}

public enum SizeEstimator {
    /// source file size * (clip duration / source duration), with the audio share removed for muted clips.
    /// Re-encoded clips (crop / watermark) are scaled by the crop's pixel area and marked approximate.
    public static func estimate(project p: Project, segment s: Segment, exactCuts: Bool = false) -> SizeEstimate {
        guard p.durationMs > 0, p.sourceBytes > 0, s.durationMs > 0 else { return SizeEstimate(bytes: 0, isApproximate: true) }
        let seconds = Double(s.durationMs) / 1000.0
        let totalSeconds = Double(p.durationMs) / 1000.0
        let audioBytes = p.hasAudio ? min(Double(p.audioBitrate) / 8.0 * totalSeconds, Double(p.sourceBytes) * 0.5) : 0
        let videoBytes = Double(p.sourceBytes) - audioBytes
        var bytes = videoBytes * (seconds / totalSeconds)
        if p.hasAudio && !s.isMuted { bytes += audioBytes * (seconds / totalSeconds) }
        let plan = ExportPlanner.plan(segment: s, defaultCrop: p.defaultCrop, watermark: p.watermark,
                                      sourceHasAudio: p.hasAudio, isHDR: p.isHDR, exactCuts: exactCuts)
        if !plan.usesPassthrough && plan.applyCrop && p.width > 0 && p.height > 0 {
            let r = CropMath.pixelRect(sourceWidth: p.width, sourceHeight: p.height, crop: plan.crop)
            let ratio = Double(r.width * r.height) / Double(p.width * p.height)
            bytes *= min(max(ratio, 0.1), 1)
        }
        return SizeEstimate(bytes: Int64(bytes.rounded()), isApproximate: !plan.usesPassthrough)
    }

    public static func totalBytes(project p: Project, segments: [Segment], exactCuts: Bool = false) -> Int64 {
        segments.reduce(0) { $0 + estimate(project: p, segment: $1, exactCuts: exactCuts).bytes }
    }
}
