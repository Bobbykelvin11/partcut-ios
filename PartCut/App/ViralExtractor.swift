import AVFoundation
import Speech
import UIKit
import Vision

/// Runs a closure once, even if several callbacks race (speech result vs. timeout).
final class OnceBox: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func run(_ f: () -> Void) {
        lock.lock()
        if done { lock.unlock(); return }
        done = true
        lock.unlock()
        f()
    }
}

final class TaskBox: @unchecked Sendable { var task: SFSpeechRecognitionTask? }

enum SpeechLang: String, CaseIterable, Identifiable {
    case enUS = "en-US", enNG = "en-NG", enGB = "en-GB"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .enUS: return "English (US)"
        case .enNG: return "English (Nigeria)"
        case .enGB: return "English (UK)"
        }
    }
}

/// Measures one split on the phone: audio (AVAssetReader), frames (AVAssetImageGenerator + Vision) and speech (SFSpeechRecognizer).
enum ViralExtractor {
    static let windowMs = 100

    // MARK: audio

    static func audioWindows(url: URL, startMs: Int, endMs: Int) async -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let track = (try? await asset.loadTracks(withMediaType: .audio))?.first else { return [] }
        return readRMS(asset: asset, track: track, startMs: startMs, endMs: endMs)
    }

    private static func readRMS(asset: AVAsset, track: AVAssetTrack, startMs: Int, endMs: Int) -> [Float] {
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        reader.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(startMs), timescale: 1000),
                                       end: CMTime(value: CMTimeValue(endMs), timescale: 1000))
        let rate = 16_000
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        let perWindow = rate * windowMs / 1000
        var windows: [Float] = []
        var acc = 0.0
        var n = 0
        while reader.status == .reading, let buffer = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(buffer) {
                let length = CMBlockBufferGetDataLength(block)
                var data = Data(count: length)
                let status = data.withUnsafeMutableBytes { raw -> OSStatus in
                    guard let base = raw.baseAddress else { return -1 }
                    return CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: base)
                }
                if status == kCMBlockBufferNoErr {
                    data.withUnsafeBytes { raw in
                        for s in raw.bindMemory(to: Int16.self) {
                            let v = Double(s) / 32768
                            acc += v * v
                            n += 1
                            if n >= perWindow {
                                windows.append(Float((acc / Double(n)).squareRoot()))
                                acc = 0; n = 0
                            }
                        }
                    }
                }
            }
            CMSampleBufferInvalidate(buffer)
        }
        if n > perWindow / 2 { windows.append(Float((acc / Double(n)).squareRoot())) }
        reader.cancelReading()
        return windows
    }

    // MARK: frames

    static func frames(url: URL, startMs: Int, endMs: Int) async -> [FrameSample] {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 320, height: 320)
        let tol = CMTime(value: 250, timescale: 1000)
        gen.requestedTimeToleranceBefore = tol
        gen.requestedTimeToleranceAfter = tol
        let dur = max(endMs - startMs, 1)
        let count = min(12, max(4, dur / 2500))
        var out: [FrameSample] = []
        for i in 0..<count {
            if Task.isCancelled { break }
            let offset = i == 0 ? min(400, dur / 4) : Int(Double(dur) * (Double(i) + 0.5) / Double(count))
            let t = startMs + min(offset, dur - 1)
            guard let cg = try? await gen.image(at: CMTime(value: CMTimeValue(t), timescale: 1000)).image else { continue }
            out.append(sample(cg, timeMs: t - startMs))
        }
        return out
    }

    static func sample(_ cg: CGImage, timeMs: Int) -> FrameSample {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        let faces = request.results ?? []
        let largest = faces.map { Double($0.boundingBox.width * $0.boundingBox.height) }.max() ?? 0
        let grid = grayGrid(cg, side: 8)
        let luma = grid.isEmpty ? 0.5 : grid.reduce(0, +) / Double(grid.count)
        return FrameSample(timeMs: timeMs, faceCount: faces.count, largestFaceArea: largest, luma: luma, grid: grid)
    }

    static func grayGrid(_ cg: CGImage, side: Int) -> [Double] {
        var pixels = [UInt8](repeating: 0, count: side * side)
        let ok: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return ok ? pixels.map { Double($0) / 255 } : []
    }

    // MARK: speech

    static func requestSpeechPermission() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .notDetermined:
            return await withCheckedContinuation { c in
                SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
            }
        default: return false
        }
    }

    /// The chosen accent first, then UK / US English as fallbacks.
    static func recognizer(for language: String) -> SFSpeechRecognizer? {
        var ids = [language]
        for f in ["en-GB", "en-US"] where !ids.contains(f) { ids.append(f) }
        for id in ids {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.isAvailable { return r }
        }
        return nil
    }

    static func exportAudio(url: URL, startMs: Int, endMs: Int) async -> URL? {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else { return nil }
        let out = Staging.directory("PartCutViral").appendingPathComponent(UUID().uuidString + ".m4a")
        session.outputURL = out
        session.outputFileType = .m4a
        session.timeRange = CMTimeRange(start: CMTime(value: CMTimeValue(startMs), timescale: 1000),
                                        end: CMTime(value: CMTimeValue(endMs), timescale: 1000))
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in session.exportAsynchronously { c.resume() } }
        return session.status == .completed ? out : nil
    }

    /// Transcribes up to the first 60 s of a split. Uses on-device recognition when the iPhone supports it.
    static func transcript(url: URL, startMs: Int, endMs: Int, recognizer: SFSpeechRecognizer) async -> (text: String, times: [Int])? {
        guard let audio = await exportAudio(url: url, startMs: startMs, endMs: min(endMs, startMs + 60_000)) else { return nil }
        defer { try? FileManager.default.removeItem(at: audio) }
        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.shouldReportPartialResults = false
        request.taskHint = .dictation
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        return await withCheckedContinuation { cont in
            let once = OnceBox()
            let box = TaskBox()
            box.task = recognizer.recognitionTask(with: request) { result, error in
                if let r = result, r.isFinal {
                    let segs = r.bestTranscription.segments
                    once.run { cont.resume(returning: (r.bestTranscription.formattedString, segs.map { Int(($0.timestamp * 1000).rounded()) })) }
                } else if error != nil {
                    once.run { cont.resume(returning: nil) }
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 45) {
                once.run { box.task?.cancel(); cont.resume(returning: nil) }
            }
        }
    }

    // MARK: all signals for one split

    static func signals(url: URL, startMs: Int, endMs: Int, aspect: Double, recognizer: SFSpeechRecognizer?) async -> ViralSignals {
        let rms = await audioWindows(url: url, startMs: startMs, endMs: endMs)
        let audio = AudioAnalysis.signals(rmsWindows: rms, windowMs: windowMs)
        let frames = await frames(url: url, startMs: startMs, endMs: endMs)
        let visual = VisualAnalysis.signals(frames: frames, durationMs: endMs - startMs)
        var transcript: TranscriptSignals?
        // Skip speech when the split is basically silent: saves time and avoids junk words.
        if let rec = recognizer, let a = audio, a.deadAirRatio < 0.9, a.meanDb > -50,
           let t = await transcript(url: url, startMs: startMs, endMs: endMs, recognizer: rec),
           !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            transcript = HookDetector.analyze(text: t.text, wordTimesMs: t.times, durationMs: min(endMs - startMs, 60_000))
        }
        return ViralSignals(durationMs: endMs - startMs, aspect: aspect, audio: audio, visual: visual, transcript: transcript)
    }
}
