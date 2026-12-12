import Foundation

public enum CropKind: String, Codable, CaseIterable, Sendable {
    case original, portrait9x16, square1x1, portrait4x5, landscape16x9, custom

    public var title: String {
        switch self {
        case .original: return "Original"
        case .portrait9x16: return "9:16"
        case .square1x1: return "1:1"
        case .portrait4x5: return "4:5"
        case .landscape16x9: return "16:9"
        case .custom: return "Custom"
        }
    }

    public var subtitle: String {
        switch self {
        case .original: return "No crop"
        case .portrait9x16: return "Reels / TikTok / Shorts"
        case .square1x1: return "Square"
        case .portrait4x5: return "Feed portrait"
        case .landscape16x9: return "Widescreen"
        case .custom: return "Your own box"
        }
    }

    /// width / height of the crop, or nil for `original` and `custom`.
    public var aspect: Double? {
        switch self {
        case .portrait9x16: return 9.0 / 16.0
        case .square1x1: return 1
        case .portrait4x5: return 4.0 / 5.0
        case .landscape16x9: return 16.0 / 9.0
        case .original, .custom: return nil
        }
    }
}

/// A rectangle in 0...1 coordinates of the upright (as displayed) video frame, origin top-left.
public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
}

public struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct Crop: Codable, Equatable, Sendable {
    public var kind: CropKind
    /// Where the preset window sits when the video is bigger than the crop (0 = left/top, 1 = right/bottom).
    public var focusX: Double
    public var focusY: Double
    public var custom: NormalizedRect

    public init(kind: CropKind = .original, focusX: Double = 0.5, focusY: Double = 0.5,
                custom: NormalizedRect = NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)) {
        self.kind = kind; self.focusX = focusX; self.focusY = focusY; self.custom = custom
    }

    public static let original = Crop(kind: .original)
    public var isOriginal: Bool { kind == .original }

    private enum CodingKeys: String, CodingKey { case kind, focusX, focusY, custom }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(CropKind.self, forKey: .kind) ?? .original
        focusX = try c.decodeIfPresent(Double.self, forKey: .focusX) ?? 0.5
        focusY = try c.decodeIfPresent(Double.self, forKey: .focusY) ?? 0.5
        custom = try c.decodeIfPresent(NormalizedRect.self, forKey: .custom) ?? NormalizedRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8)
    }
}

public enum CropMath {
    static func even(_ v: Int) -> Int { max(2, v - (v % 2)) }

    /// The crop window in pixels of the upright frame. Sizes and offsets are even (H.264/HEVC friendly) and always inside the frame.
    public static func pixelRect(sourceWidth: Int, sourceHeight: Int, crop: Crop) -> PixelRect {
        let W = max(sourceWidth, 2), H = max(sourceHeight, 2)
        switch crop.kind {
        case .original:
            return PixelRect(x: 0, y: 0, width: W, height: H)
        case .custom:
            let r = crop.custom
            let minSide = 0.05
            let w = min(max(r.width, minSide), 1)
            let h = min(max(r.height, minSide), 1)
            let x = min(max(r.x, 0), 1 - w)
            let y = min(max(r.y, 0), 1 - h)
            return fit(x: Double(W) * x, y: Double(H) * y, w: Double(W) * w, h: Double(H) * h, W: W, H: H)
        default:
            let a = crop.kind.aspect ?? 1
            var w = Double(W), h = Double(H)
            if Double(W) / Double(H) > a { w = Double(H) * a } else { h = Double(W) / a }
            let fx = min(max(crop.focusX, 0), 1), fy = min(max(crop.focusY, 0), 1)
            return fit(x: (Double(W) - w) * fx, y: (Double(H) - h) * fy, w: w, h: h, W: W, H: H)
        }
    }

    private static func fit(x: Double, y: Double, w: Double, h: Double, W: Int, H: Int) -> PixelRect {
        var pw = min(even(Int(w.rounded(.down))), even(W))
        var ph = min(even(Int(h.rounded(.down))), even(H))
        pw = min(pw, W); ph = min(ph, H)
        pw = even(pw); ph = even(ph)
        var px = Int(x.rounded()); var py = Int(y.rounded())
        px = px - (px % 2); py = py - (py % 2)
        px = min(max(px, 0), max(W - pw, 0))
        py = min(max(py, 0), max(H - ph, 0))
        px = px - (px % 2); py = py - (py % 2)
        return PixelRect(x: px, y: py, width: pw, height: ph)
    }
}
