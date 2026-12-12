import Foundation

public enum WatermarkPosition: String, Codable, CaseIterable, Sendable {
    case topLeft, topRight, bottomLeft, bottomRight, center

    public var title: String {
        switch self {
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .center: return "Center"
        }
    }
}

/// The user's own watermark. OFF by default: PartCut never adds anything to exports on its own.
public struct Watermark: Codable, Equatable, Sendable {
    public var isEnabled: Bool
    public var text: String
    /// Font size in points on a 1080 pt short side; scaled to the real export size.
    public var fontSize: Double
    public var opacity: Double
    public var position: WatermarkPosition
    /// File name of a user-chosen image stored next to the project (nil = text watermark).
    public var imageFileName: String?
    /// Image width as a fraction of the video width.
    public var imageScale: Double

    public init(isEnabled: Bool = false, text: String = "", fontSize: Double = 48, opacity: Double = 0.7,
                position: WatermarkPosition = .bottomRight, imageFileName: String? = nil, imageScale: Double = 0.2) {
        self.isEnabled = isEnabled; self.text = text; self.fontSize = fontSize; self.opacity = opacity
        self.position = position; self.imageFileName = imageFileName; self.imageScale = imageScale
    }

    public static let off = Watermark()

    /// True only when enabled AND there is something to draw.
    public var isActive: Bool {
        guard isEnabled else { return false }
        if imageFileName != nil { return true }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private enum CodingKeys: String, CodingKey { case isEnabled, text, fontSize, opacity, position, imageFileName, imageScale }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 48
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 0.7
        position = try c.decodeIfPresent(WatermarkPosition.self, forKey: .position) ?? .bottomRight
        imageFileName = try c.decodeIfPresent(String.self, forKey: .imageFileName)
        imageScale = try c.decodeIfPresent(Double.self, forKey: .imageScale) ?? 0.2
    }
}

public enum WatermarkMath {
    /// Font size in pixels for a given output size (the setting is relative to a 1080 pt short side).
    public static func fontPixels(setting: Double, outputWidth: Int, outputHeight: Int) -> Double {
        let shortSide = Double(max(1, min(outputWidth, outputHeight)))
        return min(max(setting, 8), 400) * shortSide / 1080.0
    }

    /// Top-left origin (in output pixels, y down) of an item of the given size.
    public static func origin(position: WatermarkPosition, canvasWidth: Double, canvasHeight: Double,
                              itemWidth: Double, itemHeight: Double) -> (x: Double, y: Double) {
        let margin = max(8, min(canvasWidth, canvasHeight) * 0.03)
        let left = margin
        let right = canvasWidth - itemWidth - margin
        let top = margin
        let bottom = canvasHeight - itemHeight - margin
        let cx = (canvasWidth - itemWidth) / 2
        let cy = (canvasHeight - itemHeight) / 2
        switch position {
        case .topLeft: return (max(0, left), max(0, top))
        case .topRight: return (max(0, right), max(0, top))
        case .bottomLeft: return (max(0, left), max(0, bottom))
        case .bottomRight: return (max(0, right), max(0, bottom))
        case .center: return (max(0, cx), max(0, cy))
        }
    }
}
