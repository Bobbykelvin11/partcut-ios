import AVFoundation
import CoreImage
import UIKit

enum ExportError: LocalizedError {
    case noVideo
    case silent
    case empty
    case watermark
    case unavailable
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .noVideo: return "The source video has no video track."
        case .silent: return "The export lost its sound, so PartCut discarded it."
        case .empty: return "The export produced an empty file."
        case .watermark: return "The watermark couldn't be drawn. Check its text or image."
        case .unavailable: return "This video can't be exported with any available quality setting."
        case .failed(let m): return m
        }
    }
}

struct ExportContext {
    let project: Project
    let sourceURL: URL
    let watermarkImageURL: URL?
    let exactCuts: Bool
}

enum WatermarkRenderer {
    /// A transparent image the size of the output with the watermark already positioned (drawn top-left origin).
    static func overlay(_ wm: Watermark, imageURL: URL?, width: Int, height: Int) -> CIImage? {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        var drew = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let alpha = CGFloat(min(max(wm.opacity, 0.05), 1))
            if wm.imageFileName != nil, let url = imageURL, let ui = UIImage(contentsOfFile: url.path), ui.size.width > 0 {
                let w = size.width * CGFloat(min(max(wm.imageScale, 0.05), 0.9))
                let h = w * ui.size.height / ui.size.width
                let o = WatermarkMath.origin(position: wm.position, canvasWidth: Double(size.width), canvasHeight: Double(size.height),
                                             itemWidth: Double(w), itemHeight: Double(h))
                ui.draw(in: CGRect(x: o.x, y: o.y, width: w, height: h), blendMode: .normal, alpha: alpha)
                drew = true
            } else {
                let text = wm.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                let px = WatermarkMath.fontPixels(setting: wm.fontSize, outputWidth: width, outputHeight: height)
                let shadow = NSShadow()
                shadow.shadowColor = UIColor.black.withAlphaComponent(0.55 * alpha)
                shadow.shadowOffset = CGSize(width: px * 0.04, height: px * 0.04)
                shadow.shadowBlurRadius = px * 0.08
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: px, weight: .bold),
                    .foregroundColor: UIColor.white.withAlphaComponent(alpha),
                    .shadow: shadow,
                ]
                let ns = text as NSString
                let ts = ns.size(withAttributes: attrs)
                let o = WatermarkMath.origin(position: wm.position, canvasWidth: Double(size.width), canvasHeight: Double(size.height),
                                             itemWidth: Double(ts.width), itemHeight: Double(ts.height))
                ns.draw(at: CGPoint(x: o.x, y: o.y), withAttributes: attrs)
                drew = true
            }
        }
        guard drew else { return nil }
        return CIImage(image: image)
    }
}

enum Exporter {
    private static func presetName(_ p: ExportPreset) -> String {
        switch p {
        case .passthrough: return AVAssetExportPresetPassthrough
        case .hevcHighest: return AVAssetExportPresetHEVCHighestQuality
        case .highest: return AVAssetExportPresetHighestQuality
        case .hd1080: return AVAssetExportPreset1920x1080
        }
    }

    /// Exports one clip into `dir` and returns the file. Tries the plan's presets in order; every result is checked
    /// (readable, has video, still has sound when it should) before it's accepted.
    static func export(segment: Segment, context ctx: ExportContext, to dir: URL, stem: String,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: ctx.sourceURL)
        guard let vTrack = try await asset.loadTracks(withMediaType: .video).first else { throw ExportError.noVideo }
        let aTrack = try await asset.loadTracks(withMediaType: .audio).first
        let assetDuration = try await asset.load(.duration)
        let plan = ExportPlanner.plan(segment: segment, defaultCrop: ctx.project.defaultCrop, watermark: ctx.project.watermark,
                                      sourceHasAudio: aTrack != nil, isHDR: ctx.project.isHDR, exactCuts: ctx.exactCuts)

        let start = CMTime(value: CMTimeValue(segment.startMs), timescale: 1000)
        var duration = CMTime(value: CMTimeValue(segment.durationMs), timescale: 1000)
        if CMTimeCompare(start + duration, assetDuration) > 0 { duration = assetDuration - start }
        guard CMTimeGetSeconds(duration) > 0.05 else { throw ExportError.empty }
        let range = CMTimeRange(start: start, duration: duration)

        let needsComposition = plan.applyCrop || plan.applyWatermark || (aTrack != nil && !plan.keepAudio)
        let available = AVAssetExportSession.exportPresets(compatibleWith: asset)
        let sourceExt = ctx.sourceURL.pathExtension.lowercased()
        var lastError: Error = ExportError.unavailable

        for preset in plan.presets {
            let name = presetName(preset)
            guard available.contains(name) else { continue }
            let out = dir.appendingPathComponent(stem + ".tmp")
            try? FileManager.default.removeItem(at: out)
            do {
                let exportAsset: AVAsset
                var videoComposition: AVVideoComposition?
                if needsComposition {
                    let comp = AVMutableComposition()
                    guard let cv = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ExportError.failed("Couldn't build the clip.") }
                    try cv.insertTimeRange(range, of: vTrack, at: .zero)
                    cv.preferredTransform = try await vTrack.load(.preferredTransform)
                    if plan.keepAudio, let a = aTrack,
                       let ca = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                        try ca.insertTimeRange(range, of: a, at: .zero)
                    }
                    exportAsset = comp
                    if plan.applyCrop || plan.applyWatermark {
                        videoComposition = try makeVideoComposition(for: comp, plan: plan, ctx: ctx)
                    }
                } else {
                    exportAsset = asset
                }
                guard let session = AVAssetExportSession(asset: exportAsset, presetName: name) else { throw ExportError.unavailable }
                let type = fileType(for: session, sourceExt: sourceExt)
                guard let type = type else { throw ExportError.unavailable }
                let finalURL = dir.appendingPathComponent(stem + "." + (type == .mp4 ? "mp4" : "mov"))
                try? FileManager.default.removeItem(at: finalURL)
                session.outputURL = finalURL
                session.outputFileType = type
                session.shouldOptimizeForNetworkUse = false
                if !needsComposition { session.timeRange = range }
                if let vc = videoComposition { session.videoComposition = vc }
                try await run(session, progress: progress)
                try await verify(url: finalURL, expectAudio: plan.keepAudio, expectedMs: segment.durationMs)
                return finalURL
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static func fileType(for session: AVAssetExportSession, sourceExt: String) -> AVFileType? {
        let supported = session.supportedFileTypes
        let wantMP4 = (sourceExt == "mp4" || sourceExt == "m4v")
        let order: [AVFileType] = wantMP4 ? [.mp4, .mov, .m4v] : [.mov, .mp4, .m4v]
        return order.first(where: { supported.contains($0) }) ?? supported.first
    }

    private static func makeVideoComposition(for comp: AVMutableComposition, plan: ExportPlan, ctx: ExportContext) throws -> AVVideoComposition {
        let W = ctx.project.width, H = ctx.project.height
        var renderW = W, renderH = H
        var cropCI: CGRect?
        if plan.applyCrop {
            let r = CropMath.pixelRect(sourceWidth: W, sourceHeight: H, crop: plan.crop)
            renderW = r.width; renderH = r.height
            cropCI = CGRect(x: r.x, y: H - r.y - r.height, width: r.width, height: r.height)   // Core Image: origin bottom-left
        }
        var overlay: CIImage?
        if plan.applyWatermark {
            overlay = WatermarkRenderer.overlay(ctx.project.watermark, imageURL: ctx.watermarkImageURL, width: renderW, height: renderH)
            if overlay == nil { throw ExportError.watermark }
        }
        let outRect = CGRect(x: 0, y: 0, width: renderW, height: renderH)
        let cropFinal = cropCI
        let overlayFinal = overlay
        let vc = AVMutableVideoComposition(asset: comp, applyingCIFiltersWithHandler: { request in
            var image = request.sourceImage
            if let c = cropFinal {
                image = image.cropped(to: c).transformed(by: CGAffineTransform(translationX: -c.minX, y: -c.minY))
            }
            if let ov = overlayFinal { image = ov.composited(over: image) }
            request.finish(with: image.cropped(to: outRect), context: nil)
        })
        vc.renderSize = CGSize(width: renderW, height: renderH)
        return vc
    }

    private static func run(_ session: AVAssetExportSession, progress: @escaping @Sendable (Double) -> Void) async throws {
        try await withTaskCancellationHandler {
            let poll = Task {
                while !Task.isCancelled {
                    progress(Double(session.progress))
                    try? await Task.sleep(nanoseconds: 120_000_000)
                }
            }
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                session.exportAsynchronously { c.resume() }
            }
            poll.cancel()
            switch session.status {
            case .completed: progress(1)
            case .cancelled: throw CancellationError()
            default: throw session.error ?? ExportError.failed("The export failed.")
            }
        } onCancel: {
            session.cancelExport()
        }
    }

    private static func verify(url: URL, expectAudio: Bool, expectedMs: Int) async throws {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw ExportError.empty }
        let out = AVURLAsset(url: url)
        let seconds = CMTimeGetSeconds(try await out.load(.duration))
        guard seconds.isFinite, seconds > 0.05, seconds >= Double(expectedMs) / 1000.0 * 0.5 else { throw ExportError.empty }
        guard !(try await out.loadTracks(withMediaType: .video)).isEmpty else { throw ExportError.empty }
        if expectAudio, (try await out.loadTracks(withMediaType: .audio)).isEmpty { throw ExportError.silent }
    }
}

@MainActor
final class ExportRunner: ObservableObject {
    enum Destination: String, CaseIterable, Identifiable {
        case photos = "Photos", files = "Files", share = "Share"
        var id: String { rawValue }
    }
    enum State: Equatable {
        case idle
        case running(index: Int, total: Int, progress: Double, name: String)
        case finished(summary: String, urls: [URL], failures: [String])
        case failed(String)
    }

    @Published var state: State = .idle
    private var task: Task<Void, Never>?

    var isRunning: Bool { if case .running = state { return true } else { return false } }

    func cancel() { task?.cancel() }

    func reset() { if !isRunning { state = .idle } }

    func start(project: Project, store: ProjectStore, segments: [Segment], destination: Destination,
               exactCuts: Bool, app: AppModel) {
        guard !isRunning, !segments.isEmpty else { return }
        let watermarkURL = project.watermark.imageFileName.map { store.directory(for: project.id).appendingPathComponent($0) }
        let ctx = ExportContext(project: project, sourceURL: store.sourceURL(for: project), watermarkImageURL: watermarkURL, exactCuts: exactCuts)
        state = .running(index: 1, total: segments.count, progress: 0, name: segments[0].name)
        task = Task { @MainActor in
            var album: PHAssetCollectionBox?
            if destination == .photos {
                guard await PhotoSaver.requestAccess() else {
                    self.state = .failed(PhotoSaverError.denied.localizedDescription)
                    return
                }
                album = PHAssetCollectionBox(await PhotoSaver.album())
            }
            let dir = Staging.exportDir.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var urls: [URL] = []
            var failures: [String] = []
            let total = segments.count
            for (i, seg) in segments.enumerated() {
                if Task.isCancelled { break }
                self.state = .running(index: i + 1, total: total, progress: 0, name: seg.name)
                let stem = FileNaming.outputName(projectName: project.name, index: i + 1, total: total, segmentName: seg.name, ext: "x").dropLast(2)
                do {
                    let url = try await Exporter.export(segment: seg, context: ctx, to: dir, stem: String(stem)) { p in
                        Task { @MainActor in
                            if case .running(let idx, let tot, _, let n) = self.state, idx == i + 1 { self.state = .running(index: idx, total: tot, progress: p, name: n) }
                        }
                    }
                    if destination == .photos {
                        try await PhotoSaver.saveVideo(at: url, to: album?.value)
                        try? FileManager.default.removeItem(at: url)
                    }
                    urls.append(url)
                } catch is CancellationError {
                    break
                } catch {
                    failures.append("\(seg.name): \(error.localizedDescription)")
                }
            }
            let cancelled = Task.isCancelled
            let ok = urls.count
            if cancelled {
                self.state = .failed(ok > 0 ? "Cancelled after \(ok) of \(total) clips." : "Export cancelled.")
                if destination == .photos { try? FileManager.default.removeItem(at: dir) }
                return
            }
            if ok == 0 {
                try? FileManager.default.removeItem(at: dir)
                self.state = .failed(failures.first ?? "Nothing was exported.")
                return
            }
            var summary: String
            switch destination {
            case .photos: summary = "Saved \(ok) of \(total) clip\(total == 1 ? "" : "s") to the PartCut album in Photos."
            case .files: summary = "Exported \(ok) of \(total) clip\(total == 1 ? "" : "s"). Choose where to keep them."
            case .share: summary = "Exported \(ok) of \(total) clip\(total == 1 ? "" : "s"). Pick an app to send them to."
            }
            if !failures.isEmpty { summary += " \(failures.count) failed." }
            self.state = .finished(summary: summary, urls: destination == .photos ? [] : urls, failures: failures)
            if destination == .files { Presenter.saveToFiles(urls) }
            if destination == .share { Presenter.share(urls) }
            app.refreshSizes()
        }
    }
}

import Photos
/// PHAssetCollection isn't Sendable; this box lets the main-actor task carry it.
final class PHAssetCollectionBox {
    let value: PHAssetCollection?
    init(_ v: PHAssetCollection?) { value = v }
}
