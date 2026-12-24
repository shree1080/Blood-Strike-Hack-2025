import CoreGraphics
import Foundation

public enum CoordinateMap {
    /// Gemini computer-use coordinates are normalized to a 0...999 grid.
    /// Mapping uses a 1000-unit span so the far edge stays inside the display.
    public static let grid: CGFloat = 1000

    public static func clamp(_ value: Int) -> Int {
        min(999, max(0, value))
    }

    public static func point(normalizedX: Int, normalizedY: Int, in bounds: CGRect) -> CGPoint {
        let x = bounds.origin.x + (CGFloat(clamp(normalizedX)) / grid) * bounds.width
        let y = bounds.origin.y + (CGFloat(clamp(normalizedY)) / grid) * bounds.height
        return CGPoint(x: x, y: y)
    }

    public static func normalized(point: CGPoint, in bounds: CGRect) -> (x: Int, y: Int) {
        guard bounds.width > 0, bounds.height > 0 else { return (0, 0) }
        let x = Int(((point.x - bounds.origin.x) / bounds.width) * grid)
        let y = Int(((point.y - bounds.origin.y) / bounds.height) * grid)
        return (clamp(x), clamp(y))
    }
}
