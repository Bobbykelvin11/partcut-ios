import XCTest
@testable import PartCutCore

final class CropAndPlanTests: XCTestCase {
    func testOriginalIsFullFrame() {
        XCTAssertEqual(CropMath.pixelRect(sourceWidth: 3840, sourceHeight: 2160, crop: .original), PixelRect(x: 0, y: 0, width: 3840, height: 2160))
    }
    func testNineSixteenFromLandscape4K() {
        let r = CropMath.pixelRect(sourceWidth: 3840, sourceHeight: 2160, crop: Crop(kind: .portrait9x16))
        XCTAssertEqual(r.height, 2160)
        XCTAssertEqual(r.width, 1215 - (1215 % 2))   // 2160 * 9/16 = 1215 -> even 1214
        XCTAssertEqual(r.x, 1312)
    }
    func testSquareFromPortrait() {
        let r = CropMath.pixelRect(sourceWidth: 1080, sourceHeight: 1920, crop: Crop(kind: .square1x1))
        XCTAssertEqual(r.width, 1080); XCTAssertEqual(r.height, 1080); XCTAssertEqual(r.x, 0); XCTAssertEqual(r.y, 420)
    }
    func testFourFiveFromSquare() {
        let r = CropMath.pixelRect(sourceWidth: 1000, sourceHeight: 1000, crop: Crop(kind: .portrait4x5))
        XCTAssertEqual(r.width, 800); XCTAssertEqual(r.height, 1000)
    }
    func testSixteenNineFromPortrait() {
        let r = CropMath.pixelRect(sourceWidth: 1080, sourceHeight: 1920, crop: Crop(kind: .landscape16x9))
        XCTAssertEqual(r.width, 1080); XCTAssertEqual(r.height, 606)
    }
    func testFocusMovesWindow() {
        let left = CropMath.pixelRect(sourceWidth: 1920, sourceHeight: 1080, crop: Crop(kind: .square1x1, focusX: 0))
        let right = CropMath.pixelRect(sourceWidth: 1920, sourceHeight: 1080, crop: Crop(kind: .square1x1, focusX: 1))
        XCTAssertEqual(left.x, 0); XCTAssertEqual(right.x, 840); XCTAssertEqual(right.x + right.width, 1920)
    }
    func testAllPresetsEvenAndInsideFrame() {
        let sizes = [(1920, 1080), (1080, 1920), (3840, 2160), (1001, 563), (721, 1281), (640, 480), (2, 2), (4, 3)]
        for (w, h) in sizes {
            for kind in CropKind.allCases where kind != .original {
                for f in [0.0, 0.3, 0.5, 1.0] {
                    let r = CropMath.pixelRect(sourceWidth: w, sourceHeight: h, crop: Crop(kind: kind, focusX: f, focusY: f))
                    XCTAssertEqual(r.width % 2, 0, "\(kind) \(w)x\(h)"); XCTAssertEqual(r.height % 2, 0)
                    XCTAssertEqual(r.x % 2, 0); XCTAssertEqual(r.y % 2, 0)
                    XCTAssertGreaterThanOrEqual(r.x, 0); XCTAssertGreaterThanOrEqual(r.y, 0)
                    XCTAssertLessThanOrEqual(r.x + r.width, max(w, 2), "\(kind) \(w)x\(h) f\(f)")
                    XCTAssertLessThanOrEqual(r.y + r.height, max(h, 2), "\(kind) \(w)x\(h) f\(f)")
                    XCTAssertGreaterThanOrEqual(r.width, 2); XCTAssertGreaterThanOrEqual(r.height, 2)
                }
            }
        }
    }
    func testCustomRect() {
        let c = Crop(kind: .custom, custom: NormalizedRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
        XCTAssertEqual(CropMath.pixelRect(sourceWidth: 1000, sourceHeight: 800, crop: c), PixelRect(x: 250, y: 200, width: 500, height: 400))
    }
    func testCustomRectOutOfBoundsIsClamped() {
        let c = Crop(kind: .custom, custom: NormalizedRect(x: 0.9, y: -1, width: 0.5, height: 5))
        let r = CropMath.pixelRect(sourceWidth: 1000, sourceHeight: 800, crop: c)
        XCTAssertLessThanOrEqual(r.x + r.width, 1000); XCTAssertGreaterThanOrEqual(r.y, 0); XCTAssertLessThanOrEqual(r.y + r.height, 800)
    }

    // MARK: passthrough decision
    let off = Watermark.off
    var on: Watermark { Watermark(isEnabled: true, text: "@me") }

    func testPassthroughWhenNoCropNoWatermark() {
        XCTAssertTrue(ExportPlanner.canPassthrough(crop: .original, watermark: off))
    }
    func testNoPassthroughWithCrop() {
        XCTAssertFalse(ExportPlanner.canPassthrough(crop: Crop(kind: .portrait9x16), watermark: off))
        XCTAssertFalse(ExportPlanner.canPassthrough(crop: Crop(kind: .custom), watermark: off))
    }
    func testNoPassthroughWithWatermark() { XCTAssertFalse(ExportPlanner.canPassthrough(crop: .original, watermark: on)) }
    func testEnabledButEmptyWatermarkStillPassthrough() {
        XCTAssertTrue(ExportPlanner.canPassthrough(crop: .original, watermark: Watermark(isEnabled: true, text: "   ")))
        XCTAssertTrue(ExportPlanner.canPassthrough(crop: .original, watermark: Watermark(isEnabled: false, text: "hi")))
    }
    func testImageWatermarkIsActive() { XCTAssertTrue(Watermark(isEnabled: true, imageFileName: "wm.png").isActive) }
    func testExactCutsForcesReencode() { XCTAssertFalse(ExportPlanner.canPassthrough(crop: .original, watermark: off, exactCuts: true)) }

    func testPlanPassthroughKeepsAudio() {
        let seg = Segment(name: "a", startMs: 0, endMs: 5_000)
        let p = ExportPlanner.plan(segment: seg, defaultCrop: .original, watermark: off, sourceHasAudio: true, isHDR: true)
        XCTAssertTrue(p.usesPassthrough); XCTAssertTrue(p.keepAudio); XCTAssertFalse(p.applyCrop); XCTAssertFalse(p.applyWatermark)
        XCTAssertEqual(p.presets.first, .passthrough)
    }
    func testPlanMutedPassthroughStripsAudio() {
        let seg = Segment(name: "a", startMs: 0, endMs: 5_000, isMuted: true)
        let p = ExportPlanner.plan(segment: seg, defaultCrop: .original, watermark: off, sourceHasAudio: true, isHDR: false)
        XCTAssertTrue(p.usesPassthrough); XCTAssertFalse(p.keepAudio)
    }
    func testPlanSourceWithoutAudio() {
        let seg = Segment(name: "a", startMs: 0, endMs: 5_000)
        XCTAssertFalse(ExportPlanner.plan(segment: seg, defaultCrop: .original, watermark: off, sourceHasAudio: false, isHDR: false).keepAudio)
    }
    func testPlanSegmentCropOverridesDefault() {
        var seg = Segment(name: "a", startMs: 0, endMs: 5_000)
        let defaultCrop = Crop(kind: .portrait9x16)
        XCTAssertFalse(ExportPlanner.plan(segment: seg, defaultCrop: defaultCrop, watermark: off, sourceHasAudio: true, isHDR: false).usesPassthrough)
        seg.crop = .original
        XCTAssertTrue(ExportPlanner.plan(segment: seg, defaultCrop: defaultCrop, watermark: off, sourceHasAudio: true, isHDR: false).usesPassthrough)
        seg.crop = Crop(kind: .square1x1)
        XCTAssertEqual(ExportPlanner.plan(segment: seg, defaultCrop: .original, watermark: off, sourceHasAudio: true, isHDR: false).crop.kind, .square1x1)
    }
    func testPlanReencodeChains() {
        let seg = Segment(name: "a", startMs: 0, endMs: 5_000)
        let hdr = ExportPlanner.plan(segment: seg, defaultCrop: Crop(kind: .square1x1), watermark: off, sourceHasAudio: true, isHDR: true)
        XCTAssertEqual(hdr.presets, [.hevcHighest, .highest, .hd1080]); XCTAssertTrue(hdr.applyCrop)
        let sdr = ExportPlanner.plan(segment: seg, defaultCrop: .original, watermark: on, sourceHasAudio: true, isHDR: false)
        XCTAssertEqual(sdr.presets, [.highest, .hd1080]); XCTAssertTrue(sdr.applyWatermark)
        XCTAssertFalse(sdr.presets.contains(.passthrough))
    }

    // MARK: watermark math
    func testWatermarkOrigin() {
        let tl = WatermarkMath.origin(position: .topLeft, canvasWidth: 1000, canvasHeight: 500, itemWidth: 100, itemHeight: 40)
        let br = WatermarkMath.origin(position: .bottomRight, canvasWidth: 1000, canvasHeight: 500, itemWidth: 100, itemHeight: 40)
        let c = WatermarkMath.origin(position: .center, canvasWidth: 1000, canvasHeight: 500, itemWidth: 100, itemHeight: 40)
        XCTAssertEqual(tl.x, 15); XCTAssertEqual(tl.y, 15)
        XCTAssertEqual(br.x, 885); XCTAssertEqual(br.y, 445)
        XCTAssertEqual(c.x, 450); XCTAssertEqual(c.y, 230)
    }
    func testWatermarkNeverNegativeOrigin() {
        for p in WatermarkPosition.allCases {
            let o = WatermarkMath.origin(position: p, canvasWidth: 50, canvasHeight: 50, itemWidth: 200, itemHeight: 200)
            XCTAssertGreaterThanOrEqual(o.x, 0); XCTAssertGreaterThanOrEqual(o.y, 0)
        }
    }
    func testWatermarkDefaultsOff() {
        XCTAssertFalse(Watermark().isEnabled); XCTAssertFalse(Watermark().isActive); XCTAssertFalse(Watermark.off.isActive)
    }
    func testFontScalesWithShortSide() {
        XCTAssertEqual(WatermarkMath.fontPixels(setting: 48, outputWidth: 1920, outputHeight: 1080), 48, accuracy: 0.001)
        XCTAssertEqual(WatermarkMath.fontPixels(setting: 48, outputWidth: 2160, outputHeight: 3840), 96, accuracy: 0.001)
    }
}
