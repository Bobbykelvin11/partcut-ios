import AVFoundation
import PhotosUI
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var projects: [Project] = []
    @Published var sizes: [UUID: Int64] = [:]
    @Published var totalBytes: Int64 = 0
    @Published var cacheBytes: Int64 = 0
    @Published var banner: Banner?
    @Published var editor: EditorModel?
    @Published var isImporting = false
    @Published var importStatus = ""

    let store: ProjectStore

    init() {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        var root = support.appendingPathComponent("PartCut", isDirectory: true).appendingPathComponent("Projects", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        store = ProjectStore(root: root)
        // Old exports from a previous launch are never needed again.
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appendingPathComponent("PartCutExport", isDirectory: true))
        reload()
    }

    // MARK: banners
    func show(_ kind: Banner.Kind, _ text: String) {
        let b = Banner(kind: kind, text: text)
        banner = b
        let seconds: UInt64 = kind == .error ? 8 : 4
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            if self.banner?.id == b.id { self.banner = nil }
        }
    }

    // MARK: projects
    func reload() {
        let result = store.loadAll()
        projects = result.projects
        if result.failed > 0 { show(.error, "\(result.failed) saved project\(result.failed == 1 ? "" : "s") couldn't be read and \(result.failed == 1 ? "was" : "were") skipped.") }
        refreshSizes()
    }

    func refreshSizes() {
        let store = self.store
        let ids = projects.map { $0.id }
        Task {
            let result: ([UUID: Int64], Int64, Int64) = await Task.detached(priority: .utility) {
                var map: [UUID: Int64] = [:]
                for id in ids { map[id] = store.byteSize(of: id) }
                return (map, store.totalBytes(), Staging.bytes())
            }.value
            self.sizes = result.0
            self.totalBytes = result.1
            self.cacheBytes = result.2
        }
    }

    func clearCache() {
        Staging.clear()
        refreshSizes()
        show(.success, "Cache cleared. Your saved projects were not touched.")
    }

    func delete(_ project: Project) {
        do {
            try store.delete(id: project.id)
            projects.removeAll { $0.id == project.id }
            refreshSizes()
        } catch {
            show(.error, "Couldn't delete \"\(project.name)\": \(error.localizedDescription)")
        }
    }

    func openProject(_ p: Project) {
        guard FileManager.default.fileExists(atPath: store.sourceURL(for: p).path) else {
            show(.error, "The video file for \"\(p.name)\" is missing. Delete this project and import the video again.")
            return
        }
        editor = EditorModel(project: p, store: store, app: self)
    }

    func closeEditor() {
        editor?.teardown()
        editor = nil
        reload()
    }

    // MARK: import
    /// Gallery (Photos) import through PHPickerViewController.
    func importFromGallery(_ results: [PHPickerResult]) async {
        guard let result = results.first else { return }
        isImporting = true
        importStatus = "Importing from Gallery\u{2026}"
        defer { isImporting = false }
        do {
            let url = try await GalleryImport.load(result) { fraction in
                Task { @MainActor in
                    if fraction > 0.01 && fraction < 0.999 && self.isImporting {
                        self.importStatus = "Importing from Gallery\u{2026} \(Int(fraction * 100))%"
                    }
                }
            }
            let f = DateFormatter()
            f.dateFormat = "MMM d, h:mm a"
            let suggested = result.itemProvider.suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            await importVideo(at: url, name: suggested.isEmpty ? "Video " + f.string(from: Date()) : suggested)
        } catch {
            show(.error, "Couldn't import that video from the Gallery: \(error.localizedDescription). If it's stored in iCloud, check your connection and try again, or use Pick from Files.")
        }
    }

    func importFile(_ url: URL) async {
        isImporting = true
        importStatus = "Importing from Files\u{2026}"
        defer { isImporting = false }
        await importVideo(at: url, name: url.deletingPathExtension().lastPathComponent)
    }

    private func importVideo(at tempURL: URL, name: String) async {
        let id = UUID()
        do {
            importStatus = "Saving a working copy\u{2026}"
            let dir = try store.ensureDirectory(for: id)
            let ext = tempURL.pathExtension.isEmpty ? "mov" : tempURL.pathExtension.lowercased()
            let dest = dir.appendingPathComponent("source." + ext)
            do { try FileManager.default.moveItem(at: tempURL, to: dest) }
            catch { try FileManager.default.copyItem(at: tempURL, to: dest) }
            importStatus = "Reading video\u{2026}"
            let info: VideoInfo
            do { info = try await MediaProbe.probe(url: dest) }
            catch { try? store.delete(id: id); throw error }
            let hasThumb = await MediaProbe.makeThumbnail(url: dest, to: dir.appendingPathComponent("thumb.jpg"),
                                                          atMs: min(500, info.durationMs / 2))
            let bytes = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
            let p = Project(id: id, name: name.isEmpty ? "Video" : name, sourceFileName: dest.lastPathComponent,
                            thumbnailFileName: hasThumb ? "thumb.jpg" : nil, durationMs: info.durationMs,
                            width: info.width, height: info.height, frameRate: info.frameRate,
                            hasAudio: info.hasAudio, isHDR: info.isHDR, sourceBytes: bytes, audioBitrate: info.audioBitrate)
            try store.save(p)
            reload()
            openProject(p)
        } catch {
            try? store.delete(id: id)
            show(.error, "Couldn't import that video: \(error.localizedDescription)")
        }
    }
}
