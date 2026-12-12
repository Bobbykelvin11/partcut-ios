import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// App folders for temporary files. Everything in here is safe to delete when no export is running.
enum Staging {
    static func directory(_ name: String) -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    static var importDir: URL { directory("PartCutImport") }
    static var exportDir: URL { directory("PartCutExport") }

    static func bytes() -> Int64 {
        ProjectStore.directorySize(importDir) + ProjectStore.directorySize(exportDir)
    }

    static func clear() {
        for d in [importDir, exportDir] {
            if let items = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) {
                for i in items { try? FileManager.default.removeItem(at: i) }
            }
        }
    }
}

/// A video copied out of the Photos library into the app sandbox.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = Staging.importDir.appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedMovie(url: dest)
        }
    }
}

struct VideoInfo {
    var durationMs: Int
    var width: Int
    var height: Int
    var frameRate: Double
    var hasAudio: Bool
    var isHDR: Bool
    var audioBitrate: Int
}

struct AppError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

enum MediaProbe {
    static func probe(url: URL) async throws -> VideoInfo {
        let asset = AVURLAsset(url: url)
        let playable = try await asset.load(.isPlayable)
        let duration = try await asset.load(.duration)
        let vTracks = try await asset.loadTracks(withMediaType: .video)
        let aTracks = try await asset.loadTracks(withMediaType: .audio)
        guard playable, let v = vTracks.first else { throw AppError("This file isn't a video iOS can play. Try a .mov or .mp4.") }
        let natural = try await v.load(.naturalSize)
        let transform = try await v.load(.preferredTransform)
        let fps = try await v.load(.nominalFrameRate)
        let rect = CGRect(origin: .zero, size: natural).applying(transform)
        let seconds = CMTimeGetSeconds(duration)
        guard seconds.isFinite, seconds > 0.2 else { throw AppError("That video is too short or has no readable length.") }
        var abr = 0
        if let a = aTracks.first { abr = Int((try? await a.load(.estimatedDataRate)) ?? 0) }
        return VideoInfo(durationMs: Int((seconds * 1000).rounded()),
                         width: max(2, Int(abs(rect.width).rounded())),
                         height: max(2, Int(abs(rect.height).rounded())),
                         frameRate: fps > 0 ? Double(fps) : 30,
                         hasAudio: !aTracks.isEmpty,
                         isHDR: v.hasMediaCharacteristic(.containsHDRVideo),
                         audioBitrate: abr)
    }

    static func makeThumbnail(url: URL, to dest: URL, atMs: Int = 500) async -> Bool {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        for t in [CMTime(value: CMTimeValue(atMs), timescale: 1000), .zero] {
            if let result = try? await gen.image(at: t), let data = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.8) {
                do { try data.write(to: dest, options: .atomic); return true } catch { continue }
            }
        }
        return false
    }
}
