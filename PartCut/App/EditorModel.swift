import AVFoundation
import Speech
import SwiftUI
import UIKit

enum EditorTab: String, CaseIterable, Identifiable {
    case parts, interval, manual, clips, viral, style
    var id: String { rawValue }
    var title: String {
        switch self {
        case .parts: return "Parts"
        case .interval: return "Interval"
        case .manual: return "Manual"
        case .clips: return "Clips"
        case .viral: return "Viral"
        case .style: return "Style"
        }
    }
    var icon: String {
        switch self {
        case .parts: return "square.split.2x1"
        case .interval: return "timer"
        case .manual: return "scissors"
        case .clips: return "list.bullet.rectangle"
        case .viral: return "flame.fill"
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

    // Viral AI Analyzer
    @Published var viralBusy = false
    @Published var viralProgress: Double = 0
    @Published var viralStatus = ""
    @Published var viralSort: ViralSortMode = .order
    @Published var viralPicksOnly = false
    private var viralTask: Task<Void, Never>?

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
        viralTask?.cancel()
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
        let segs: [Segment] = all ? project.enabledSegments : (selected.map { [$0] } ?? [])
        startExport(segments: segs, destination: destination,
                    emptyMessage: all ? "Turn on at least one clip to export." : "Select a clip first.")
    }

    /// "Export Top Viral Picks": only the highest-scoring splits.
    func startExportTopPicks(destination: ExportRunner.Destination) {
        startExport(segments: topViralExport, destination: destination,
                    emptyMessage: "Tap Analyze Viral Picks first (in the Viral tab).")
    }

    private func startExport(segments segs: [Segment], destination: ExportRunner.Destination, emptyMessage: String) {
        guard let app = app else { return }
        guard !segs.isEmpty else {
            app.show(.error, emptyMessage)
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

    // MARK: viral AI analyzer
    func viralReport(_ s: Segment) -> ViralReport? { project.viral?.report(for: s) }

    /// Splits shown in the Viral tab: optionally only Top Picks, sorted by video order or by viral score.
    var viralSegments: [Segment] {
        let base = viralPicksOnly ? ViralSorting.topPicks(project.segments, analysis: project.viral) : project.segments
        return ViralSorting.sorted(base, analysis: project.viral, mode: viralSort)
    }

    var topViralExport: [Segment] { ViralSorting.exportPicks(project.segments, analysis: project.viral) }

    var viralIsStale: Bool { project.viral.map { $0.isStale(for: project.segments) } ?? false }

    /// Output aspect (width / height) of a split after its crop.
    func outputAspect(_ s: Segment) -> Double {
        let r = CropMath.pixelRect(sourceWidth: project.width, sourceHeight: project.height, crop: effectiveCrop(s))
        return Double(max(r.width, 1)) / Double(max(r.height, 1))
    }

    func cancelViral() {
        viralTask?.cancel()
        viralTask = nil
        viralBusy = false
        viralStatus = ""
    }

    func analyzeViral() {
        guard !viralBusy else { return }
        let segs = project.segments.filter { SegmentRules.issues(for: $0, durationMs: duration).isEmpty }
        guard !segs.isEmpty else { app?.show(.error, "Create some splits first (Parts, Interval or Manual)."); return }
        pause()
        viralBusy = true
        viralProgress = 0
        viralStatus = "Getting ready\u{2026}"
        let url = store.sourceURL(for: project)
        let hasAudio = project.hasAudio
        let defaults = UserDefaults.standard
        let lang = defaults.string(forKey: "viralSpeechLang") ?? SpeechLang.enUS.rawValue
        let useSpeech = defaults.object(forKey: "viralUseSpeech") as? Bool ?? true
        let useAI = defaults.object(forKey: "viralUseAI") as? Bool ?? true
        let aspects = Dictionary(uniqueKeysWithValues: segs.map { ($0.id, outputAspect($0)) })
        viralTask = Task { @MainActor in
            var notes: [String] = []
            var recognizer: SFSpeechRecognizer?
            if !useSpeech {
                notes.append("Speech listening is off (Settings).")
            } else if !hasAudio {
                notes.append("This video has no sound, so speech was skipped.")
            } else if await ViralExtractor.requestSpeechPermission() {
                recognizer = ViralExtractor.recognizer(for: lang)
                if let r = recognizer {
                    let used = r.locale.identifier.replacingOccurrences(of: "_", with: "-")
                    if used != lang { notes.append("\(lang) speech isn't available on this iPhone, used \(used).") }
                } else {
                    notes.append("Speech skipped: speech recognition isn't available right now (offline?).")
                }
            } else {
                notes.append("Speech skipped: allow Speech Recognition for PartCut in iPhone Settings to score spoken hooks.")
            }
            var inputs: [ViralClipInput] = []
            let aiShare = useAI ? 0.85 : 1.0
            for (i, s) in segs.enumerated() {
                if Task.isCancelled { return }
                self.viralStatus = "Analyzing \(s.name) (\(i + 1) of \(segs.count))\u{2026}"
                let sig = await ViralExtractor.signals(url: url, startMs: s.startMs, endMs: s.endMs,
                                                       aspect: aspects[s.id] ?? 1, recognizer: recognizer)
                inputs.append(ViralClipInput(segmentID: s.id, name: s.name, startMs: s.startMs, endMs: s.endMs, signals: sig))
                self.viralProgress = Double(i + 1) / Double(segs.count) * aiShare
            }
            if Task.isCancelled { return }
            var analysis = ViralAnalyzer.analyze(inputs, language: lang, notes: notes)
            if useAI {
                for reasoner in ViralReasoners.cascade() {
                    if Task.isCancelled { return }
                    self.viralStatus = "Asking \(reasoner.engine.title)\u{2026}"
                    do {
                        analysis = try await ViralAI.refine(analysis, signals: inputs.map { $0.signals }, with: reasoner,
                                                            batch: reasoner.engine == .appleIntelligence ? 4 : 8)
                        break
                    } catch {
                        analysis.notes.append("\(reasoner.engine.title) skipped: \(error.localizedDescription)")
                    }
                }
            }
            if Task.isCancelled { return }
            self.project.viral = analysis
            self.viralProgress = 1
            self.viralBusy = false
            self.viralStatus = ""
            self.viralSort = .score
            self.saveNow()
            let picks = analysis.topPicks.count
            let best = analysis.reports.map { $0.score }.max() ?? 0
            self.app?.show(.success, picks > 0
                ? "\u{1F525} \(picks) Top Pick\(picks == 1 ? "" : "s") likely to blow up!"
                : "Viral analysis done. Best split scored \(best)/100.")
        }
    }
}
