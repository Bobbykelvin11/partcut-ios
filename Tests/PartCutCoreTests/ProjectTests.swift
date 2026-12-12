import XCTest
@testable import PartCutCore

final class ProjectTests: XCTestCase {
    var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("partcut-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func sample(name: String = "Holiday", updated: TimeInterval = 1_700_000_000) -> Project {
        var segs = SplitEngine.splitByParts(durationMs: 125_250, parts: 3)
        segs[1].isMuted = true
        segs[2].isEnabled = false
        segs[0].crop = Crop(kind: .custom, focusX: 0.2, focusY: 0.8, custom: NormalizedRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6))
        segs[0].name = "Intro"
        return Project(name: name, createdAt: Date(timeIntervalSince1970: 1_699_000_000), updatedAt: Date(timeIntervalSince1970: updated),
                       sourceFileName: "source.mov", thumbnailFileName: "thumb.jpg", durationMs: 125_250, width: 3840, height: 2160,
                       frameRate: 59.94, hasAudio: true, isHDR: true, segments: segs, defaultCrop: Crop(kind: .portrait9x16, focusX: 0.4),
                       watermark: Watermark(isEnabled: true, text: "@bobby", fontSize: 60, opacity: 0.5, position: .topLeft, imageFileName: "wm.png", imageScale: 0.3),
                       partsCount: 3, intervalSeconds: 45, remainder: .merge)
    }

    func testJSONRoundTrip() throws {
        let p = sample()
        let data = try ProjectCoding.encode(p)
        XCTAssertEqual(try ProjectCoding.decode(data), p)
    }
    func testJSONContainsTimecodesAsExactIntegers() throws {
        let json = String(decoding: try ProjectCoding.encode(sample()), as: UTF8.self)
        XCTAssertTrue(json.contains("\"durationMs\" : 125250"))
    }
    func testSaveAndLoad() throws {
        let store = ProjectStore(root: root)
        let p = sample()
        try store.save(p)
        let loaded = store.loadAll()
        XCTAssertEqual(loaded.projects, [p]); XCTAssertEqual(loaded.failed, 0)
    }
    func testOverwriteKeepsOne() throws {
        let store = ProjectStore(root: root)
        var p = sample()
        try store.save(p)
        p.segments[0].name = "Changed"
        try store.save(p)
        XCTAssertEqual(store.loadAll().projects.count, 1)
        XCTAssertEqual(store.loadAll().projects[0].segments[0].name, "Changed")
    }
    func testLoadAllSortedNewestFirst() throws {
        let store = ProjectStore(root: root)
        let a = sample(name: "old", updated: 1_700_000_000), b = sample(name: "new", updated: 1_800_000_000)
        var a2 = a; a2.id = UUID()
        try store.save(a2); try store.save(b)
        XCTAssertEqual(store.loadAll().projects.map { $0.name }, ["new", "old"])
    }
    func testCorruptProjectIsSkippedAndCounted() throws {
        let store = ProjectStore(root: root)
        try store.save(sample())
        let bad = store.directory(for: UUID())
        try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: bad.appendingPathComponent("project.json"))
        let r = store.loadAll()
        XCTAssertEqual(r.projects.count, 1); XCTAssertEqual(r.failed, 1)
    }
    func testDeleteRemovesFolder() throws {
        let store = ProjectStore(root: root)
        let p = sample()
        try store.save(p)
        try Data(count: 1000).write(to: store.sourceURL(for: p))
        try store.delete(id: p.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.directory(for: p.id).path))
        XCTAssertTrue(store.loadAll().projects.isEmpty)
        XCTAssertNoThrow(try store.delete(id: p.id))
    }
    func testSizes() throws {
        let store = ProjectStore(root: root)
        let p = sample()
        try store.save(p)
        try Data(count: 5000).write(to: store.sourceURL(for: p))
        XCTAssertGreaterThanOrEqual(store.byteSize(of: p.id), 5000)
        XCTAssertEqual(store.totalBytes(), store.byteSize(of: p.id))
        XCTAssertEqual(store.byteSize(of: UUID()), 0)
    }
    func testLoadFromEmptyOrMissingRoot() {
        XCTAssertTrue(ProjectStore(root: root.appendingPathComponent("nope")).loadAll().projects.isEmpty)
    }
    func testOlderJSONWithMissingFieldsStillLoads() throws {
        let id = UUID().uuidString
        let json = """
        {"id":"\(id)","sourceFileName":"a.mov","durationMs":9000,"segments":[{"startMs":0,"endMs":9000}]}
        """
        let p = try ProjectCoding.decode(Data(json.utf8))
        XCTAssertEqual(p.segments.count, 1); XCTAssertFalse(p.segments[0].isMuted); XCTAssertTrue(p.segments[0].isEnabled)
        XCTAssertFalse(p.watermark.isEnabled); XCTAssertTrue(p.defaultCrop.isOriginal)
    }
    func testNewProjectDefaultsToOneFullSegmentUnmutedNoWatermark() {
        let p = Project(name: "x", sourceFileName: "a.mov", durationMs: 8_000)
        XCTAssertEqual(p.segments.count, 1); XCTAssertEqual(p.segments[0].startMs, 0); XCTAssertEqual(p.segments[0].endMs, 8_000)
        XCTAssertFalse(p.segments[0].isMuted); XCTAssertFalse(p.watermark.isActive); XCTAssertTrue(p.defaultCrop.isOriginal)
    }
    func testEnabledSegments() {
        var p = sample()
        XCTAssertEqual(p.enabledSegments.count, 2)
        p.segments[0].isEnabled = false
        XCTAssertEqual(p.enabledSegments.count, 1)
    }

    // MARK: naming / formatting
    func testSanitize() {
        XCTAssertEqual(FileNaming.sanitize("a/b:c*d?e\"f<g>h|i"), "a_b_c_d_e_f_g_h_i")
        XCTAssertEqual(FileNaming.sanitize("   "), "Clip")
        XCTAssertEqual(FileNaming.sanitize("..hidden.."), "hidden")
        XCTAssertEqual(FileNaming.sanitize(String(repeating: "x", count: 200)).count, 60)
    }
    func testOutputName() {
        XCTAssertEqual(FileNaming.outputName(projectName: "Trip", index: 3, total: 12, segmentName: "Part 3", ext: "mov"), "Trip_03_Part 3.mov")
        XCTAssertEqual(FileNaming.outputName(projectName: "Trip", index: 7, total: 120, segmentName: "x", ext: ".MP4"), "Trip_007_x.mp4")
    }
    func testByteFormat() {
        XCTAssertEqual(ByteFormat.string(0), "0 B")
        XCTAssertEqual(ByteFormat.string(1536), "1.5 KB")
        XCTAssertEqual(ByteFormat.string(5 * 1024 * 1024), "5.0 MB")
        XCTAssertEqual(ByteFormat.string(3 * 1024 * 1024 * 1024), "3.0 GB")
    }
}
