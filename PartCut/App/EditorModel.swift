import AVFoundation
import SwiftUI
import UIKit

enum EditorTab: String, CaseIterable, Identifiable {
    case parts, interval, manual, clips, style
    var id: String { rawValue }
    var title: String {
        switch self {
        case .parts: return "Parts"
        case .interval: return "Interval"
        case .manual: return "Manual"
        case .clips: return "Clips"
        case .style: return "Style"
        }
    }
    var icon: String {
        switch self {
        case .parts: return "square.split.2x1"
        case .interval: return "timer"
        case .manual: return "scissors"
        case .clips: return "list.bullet.rectangle"
        case .style: return "crop"
        }
    }
}

@MainActor
final class EditorModel: ObservableObject, Identifiable {
    let id = UUID()
    @Published var project: Project { didSet { scheduleSave() } }
    @Published var selectedID: UUID? { didSet { applyPreviewMute() } }
    @Published var currentMs = 0
    @Published var isPlaying = false
    @Published var filmstrip: [UIImage] = []
    @Published var tab: EditorTab = .parts

    let player: AVPlayer
    let exporter = ExportRunner()
    let store: ProjectStore
    weak var app: AppModel?

    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var saveTask: Task<Void, Never>?
    private var filmTask: Task<Void, Never>?
    private var playUntilMs: Int?
    private var isScrubbing = false

    init(project: Project, store: ProjectStore, app: AppModel) {
        self.project = project
        self.store = store
        self.app = app
        self.selectedID = project.segments.first?.id
        self.player = AVPlayer(url: store.sourceURL(for: project))
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(time) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isPlaying = false; self?.playUntilMs = nil }
        }
        applyPreviewMute()
        loadFilmstrip()
    }

    // MARK: derived
    var duration: Int { project.durationMs }
    var selected: Segment? { project.segments.first(where: { $0.id == selectedID }) }
    var exactCuts: Bool { UserDefaults.standard.bool(forKey: "exactCuts") }

    func effectiveCrop(_ s: Segment?) -> Crop { s?.crop ?? project.defaultCrop }

    func estimate(_ s: Segment) -> SizeEstimate { SizeEstimator.estimate(project: project, segment: s, exactCuts: exactCuts) }

    func index(of id: UUID) -> Int? { project.segments.firstIndex(where: { $0.id == id }) }

    // MARK: lifecycle
    func teardown() {
        saveTask?.cancel()
        filmTask?.cancel()
        saveNow()
        if let t = timeObserver { player.removeTimeObserver(t); timeObserver = nil }
        if let e = endObserver { NotificationCenter.default.removeObserver(e); endObserver = nil }
        player.pause()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { self.saveNow() }
        }
    }

    func saveNow() {
        var p = project
        p.updatedAt = Date()
        do { try store.save(p) } catch { app?.show(.error, "Couldn't save your project: \(error.localizedDescription)") }
    }

    private func loadFilmstrip() {
        let url = store.sourceURL(for: project)
        let dur = project.durationMs
        filmTask = Task { @MainActor in
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: 240, height: 240)
            gen.requestedTimeToleranceBefore = .positiveInfinity
            gen.requestedTimeToleranceAfter = .positiveInfinity
            let count = 12
            var images: [UIImage] = []
            for i in 0..<count {
                if Task.isCancelled { return }
                let ms = (i * 2 + 1) * dur / (count * 2)
                if let r = try? await gen.image(at: CMTime(value: CMTimeValue(ms), timescale: 1000)) {
                    images.append(UIImage(cgImage: r.image))
                } else if let last = images.last {
                    images.append(last)
                }
                self.filmstrip = images
            }
        }
    }

    // MARK: playback
    private func tick(_ t: CMTime) {
        guard !isScrubbing else { return }
        let ms = Int((CMTimeGetSeconds(t) * 1000).rounded())
        guard ms >= 0 else { return }
        currentMs = min(ms, duration)
        if let u = playUntilMs, ms >= u {
            player.pause()
            isPlaying = false
            playUntilMs = nil
        }
    }

    private func applyPreviewMute() { player.isMuted = selected?.isMuted ?? false }

    func seek(toMs ms: Int) {
        let clamped = min(max(ms, 0), duration)
        currentMs = clamped
        player.seek(to: CMTime(value: CMTimeValue(clamped), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func beginScrub() { isScrubbing = true; pause() }
    func endScrub() { isScrubbing = false }

    func pause() { player.pause(); isPlaying = false; playUntilMs = nil }

    func togglePlay() {
        if isPlaying { pause(); return }
        if currentMs >= duration - 30 { seek(toMs: 0) }
        playUntilMs = nil
        player.play()
        isPlaying = true
    }

    func playSelected() {
        guard let s = selected else { return }
        seek(toMs: s.startMs)
        playUntilMs = s.endMs
        player.play()
        isPlaying = true
    }

    func stepFrames(_ n: Int) {
        let frameMs = max(1, Int((1000.0 / max(project.frameRate, 1)).rounded()))
        seek(toMs: currentMs + n * frameMs)
    }

    func nudge(seconds: Double) { seek(toMs: currentMs + Int(seconds * 1000)) }

    // MARK: selection / editing
    func select(_ id: UUID, seek: Bool = true) {
        selectedID = id
        if seek, let s = project.segments.first(where: { $0.id == id }) { seekIfOutside(s) }
    }

    private func seekIfOutside(_ s: Segment) {
        if currentMs < s.startMs || currentMs > s.endMs { seek(toMs: s.startMs) }
    }

    private func replaceAll(_ segs: [Segment], message: String) {
        var out = segs
        if !project.segments.isEmpty && project.segments.allSatisfy({ $0.isMuted }) { out = SplitEngine.setMuted(out, muted: true) }
        project.segments = out
        selectedID = out.first?.id
        if let f = out.first { seek(toMs: f.startMs) }
        app?.show(.success, message)
    }

    func applyParts(_ n: Int) {
        let segs = SplitEngine.splitByParts(durationMs: duration, parts: n)
        guard !segs.isEmpty else { app?.show(.error, "This video is too short to split."); return }
        project.partsCount = n
        replaceAll(segs, message: "Split into \(segs.count) equal parts.")
    }

    func applyInterval(ms: Int, remainder: RemainderPolicy) {
        let segs = SplitEngine.splitByInterval(durationMs: duration, intervalMs: ms, remainder: remainder)
        guard !segs.isEmpty else { app?.show(.error, "That interval doesn't fit this video."); return }
        project.intervalSeconds = Double(ms) / 1000
        project.remainder = remainder
        replaceAll(segs, message: "Created \(segs.count) clip\(segs.count == 1 ? "" : "s") of \(Timecode.spoken(ms: ms)).")
    }

    func splitHere() {
        pause()
        guard let out = SplitEngine.splitAtPlayhead(project.segments, atMs: currentMs, preferring: selectedID) else {
            app?.show(.info, "Move the playhead inside a clip (at least 0.1 s from its edges), then tap Split Here.")
            return
        }
        project.segments = out.segments
        selectedID = out.selectedID
        app?.show(.success, "Split at \(Timecode.format(ms: currentMs)).")
    }

    func addSegment() {
        guard let out = SplitEngine.addSegment(project.segments, startMs: currentMs, lengthMs: 5000, durationMs: duration) else {
            app?.show(.error, "This video is too short to add a clip.")
            return
        }
        project.segments = out.segments
        selectedID = out.selectedID
        if let s = out.segments.first(where: { $0.id == out.selectedID }) { seek(toMs: s.startMs) }
        app?.show(.success, "Added a 5 second clip. Drag its handles or set exact times in Clips.")
    }

    func update(_ id: UUID, _ change: (inout Segment) -> Void) {
        guard let i = index(of: id) else { return }
        var s = project.segments[i]
        change(&s)
        project.segments[i] = s
        if id == selectedID { applyPreviewMute() }
    }

    func setTimes(_ id: UUID, startMs: Int, endMs: Int) {
        update(id) { s in
            s.startMs = startMs
            s.endMs = endMs
            s = SegmentRules.clamp(s, durationMs: self.duration)
        }
    }

    /// Dragging a timeline handle.
    func moveHandle(_ id: UUID, isStart: Bool, toMs ms: Int) {
        update(id) { s in
            if isStart { s.startMs = min(max(0, ms), s.endMs - SegmentRules.minLengthMs) }
            else { s.endMs = max(min(self.duration, ms), s.startMs + SegmentRules.minLengthMs) }
        }
        seek(toMs: ms)
    }

    func setStartToPlayhead() {
        guard let s = selected else { return }
        guard currentMs <= s.endMs - SegmentRules.minLengthMs else { app?.show(.info, "The start must be before the end of the clip."); return }
        setTimes(s.id, startMs: currentMs, endMs: s.endMs)
    }

    func setEndToPlayhead() {
        guard let s = selected else { return }
        guard currentMs >= s.startMs + SegmentRules.minLengthMs else { app?.show(.info, "The end must be after the start of the clip."); return }
        setTimes(s.id, startMs: s.startMs, endMs: currentMs)
    }

    func move(_ id: UUID, by delta: Int) { project.segments = SplitEngine.move(project.segments, id: id, by: delta) }

    func delete(_ id: UUID) {
        project.segments = SplitEngine.delete(project.segments, id: id)
        if selectedID == id { selectedID = project.segments.first?.id }
    }

    func setMuteAll(_ muted: Bool) {
        project.segments = SplitEngine.setMuted(project.segments, muted: muted)
        applyPreviewMute()
        app?.show(.info, muted ? "All clips will export without sound." : "All clips will keep their sound.")
    }

    func setWatermarkImage(_ data: Data) -> Bool {
        guard let image = UIImage(data: data), let png = image.pngData() else {
            app?.show(.error, "That image couldn't be read.")
            return false
        }
        do {
            let dir = try store.ensureDirectory(for: project.id)
            try png.write(to: dir.appendingPathComponent("watermark.png"), options: .atomic)
            project.watermark.imageFileName = "watermark.png"
            return true
        } catch {
            app?.show(.error, "Couldn't save the watermark image: \(error.localizedDescription)")
            return false
        }
    }

    func clearWatermarkImage() {
        if let f = project.watermark.imageFileName {
            try? FileManager.default.removeItem(at: store.directory(for: project.id).appendingPathComponent(f))
        }
        project.watermark.imageFileName = nil
    }

    // MARK: export
    func startExport(all: Bool, destination: ExportRunner.Destination) {
        guard let app = app else { return }
        let segs: [Segment] = all ? project.enabledSegments : (selected.map { [$0] } ?? [])
        guard !segs.isEmpty else {
            app.show(.error, all ? "Turn on at least one clip to export." : "Select a clip first.")
            return
        }
        for s in segs where !SegmentRules.issues(for: s, durationMs: duration).isEmpty {
            app.show(.error, "\"\(s.name)\" has invalid times. Fix it in Clips first.")
            return
        }
        pause()
        saveNow()
        exporter.start(project: project, store: store, segments: segs, destination: destination, exactCuts: exactCuts, app: app)
    }
}
