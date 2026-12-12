import Foundation

public struct Project: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    /// File name of the copied source video inside the project folder.
    public var sourceFileName: String
    public var thumbnailFileName: String?
    public var durationMs: Int
    /// Upright (as displayed) size in pixels.
    public var width: Int
    public var height: Int
    public var frameRate: Double
    public var hasAudio: Bool
    public var isHDR: Bool
    /// Size of the source file in bytes and its audio bitrate (bits/s, 0 = unknown): used for the per-clip size estimate.
    public var sourceBytes: Int64
    public var audioBitrate: Int

    public var segments: [Segment]
    public var defaultCrop: Crop
    public var watermark: Watermark

    // Last-used split settings, so reopening a project feels the same.
    public var partsCount: Int
    public var intervalSeconds: Double
    public var remainder: RemainderPolicy

    /// Viral AI Analyzer results (scores, platform fit, captions). nil until the user taps Analyze Viral Picks.
    public var viral: ViralAnalysis?

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date(), updatedAt: Date = Date(),
                sourceFileName: String, thumbnailFileName: String? = nil, durationMs: Int,
                width: Int = 0, height: Int = 0, frameRate: Double = 30, hasAudio: Bool = true, isHDR: Bool = false,
                sourceBytes: Int64 = 0, audioBitrate: Int = 0,
                segments: [Segment]? = nil, defaultCrop: Crop = .original, watermark: Watermark = .off,
                partsCount: Int = 2, intervalSeconds: Double = 30, remainder: RemainderPolicy = .keep,
                viral: ViralAnalysis? = nil) {
        self.id = id; self.name = name; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.sourceFileName = sourceFileName; self.thumbnailFileName = thumbnailFileName
        self.durationMs = durationMs; self.width = width; self.height = height; self.frameRate = frameRate
        self.hasAudio = hasAudio; self.isHDR = isHDR
        self.sourceBytes = sourceBytes; self.audioBitrate = audioBitrate
        self.segments = segments ?? [Segment(name: SplitEngine.defaultName(1), startMs: 0, endMs: durationMs)]
        self.defaultCrop = defaultCrop; self.watermark = watermark
        self.partsCount = partsCount; self.intervalSeconds = intervalSeconds; self.remainder = remainder
        self.viral = viral
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, createdAt, updatedAt, sourceFileName, thumbnailFileName, durationMs, width, height
        case frameRate, hasAudio, isHDR, sourceBytes, audioBitrate, segments, defaultCrop, watermark, partsCount, intervalSeconds, remainder, viral
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Video"
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
        sourceFileName = try c.decode(String.self, forKey: .sourceFileName)
        thumbnailFileName = try c.decodeIfPresent(String.self, forKey: .thumbnailFileName)
        durationMs = try c.decode(Int.self, forKey: .durationMs)
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        frameRate = try c.decodeIfPresent(Double.self, forKey: .frameRate) ?? 30
        hasAudio = try c.decodeIfPresent(Bool.self, forKey: .hasAudio) ?? true
        isHDR = try c.decodeIfPresent(Bool.self, forKey: .isHDR) ?? false
        sourceBytes = try c.decodeIfPresent(Int64.self, forKey: .sourceBytes) ?? 0
        audioBitrate = try c.decodeIfPresent(Int.self, forKey: .audioBitrate) ?? 0
        segments = try c.decodeIfPresent([Segment].self, forKey: .segments) ?? []
        defaultCrop = try c.decodeIfPresent(Crop.self, forKey: .defaultCrop) ?? .original
        watermark = try c.decodeIfPresent(Watermark.self, forKey: .watermark) ?? .off
        partsCount = try c.decodeIfPresent(Int.self, forKey: .partsCount) ?? 2
        intervalSeconds = try c.decodeIfPresent(Double.self, forKey: .intervalSeconds) ?? 30
        remainder = try c.decodeIfPresent(RemainderPolicy.self, forKey: .remainder) ?? .keep
        // A damaged viral block never stops the project from opening.
        viral = (try? c.decodeIfPresent(ViralAnalysis.self, forKey: .viral)) ?? nil
    }

    public var enabledSegments: [Segment] { segments.filter { $0.isEnabled } }
}

public enum ProjectCoding {
    public static func encode(_ project: Project) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(project)
    }

    public static func decode(_ data: Data) throws -> Project {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(Project.self, from: data)
    }
}

/// Saved projects on disk: `<root>/<uuid>/project.json` plus the copied video, thumbnail and watermark image.
public struct ProjectStore {
    public let root: URL
    public static let jsonName = "project.json"

    public init(root: URL) { self.root = root }

    public func directory(for id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }

    public func sourceURL(for p: Project) -> URL { directory(for: p.id).appendingPathComponent(p.sourceFileName) }

    public func thumbnailURL(for p: Project) -> URL? {
        p.thumbnailFileName.map { directory(for: p.id).appendingPathComponent($0) }
    }

    @discardableResult
    public func ensureDirectory(for id: UUID) throws -> URL {
        let dir = directory(for: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func save(_ project: Project) throws {
        let dir = try ensureDirectory(for: project.id)
        let data = try ProjectCoding.encode(project)
        try data.write(to: dir.appendingPathComponent(Self.jsonName), options: .atomic)
    }

    /// All readable projects, newest first. `failed` counts folders whose JSON could not be read.
    public func loadAll() -> (projects: [Project], failed: Int) {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return ([], 0) }
        var out: [Project] = []
        var failed = 0
        for d in dirs {
            let json = d.appendingPathComponent(Self.jsonName)
            guard fm.fileExists(atPath: json.path) else { continue }
            if let data = try? Data(contentsOf: json), let p = try? ProjectCoding.decode(data) { out.append(p) } else { failed += 1 }
        }
        out.sort { $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.name < $1.name }
        return (out, failed)
    }

    public func delete(id: UUID) throws {
        let dir = directory(for: id)
        if FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
    }

    public func byteSize(of id: UUID) -> Int64 { Self.directorySize(directory(for: id)) }

    public func totalBytes() -> Int64 { Self.directorySize(root) }

    public static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in e {
            let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
        }
        return total
    }
}
