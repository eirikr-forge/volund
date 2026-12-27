import Figure
import Foundation

#if canImport(CoreGraphics)
    import CoreGraphics
#endif

/// Where the camera stands for a shot, so that the figure fills its window on the screen and the rest of the view shows the forge
/// round it.
public struct FigureCamera: Sendable {
    public let eye: Vec
    public let lens: Lens
    /// Of the whole view from top to bottom, in degrees.
    public let angle: Double

    /// - Parameters:
    ///   - window: where on the screen the figure belongs, in points.
    ///   - size: of the whole view.
    public init(for shot: FigureShot, in window: CGRect, of size: CGSize) {
        lens = Lens(angle: shot.angle)
        // As large as the window allows, in its width or in its height.
        let metres = max(shot.width / Double(window.width / 2), shot.height / Double(window.height / 2))
        let far = max(shot.width, shot.height) * Framing.distance
        let aside = lens.right * (Double(size.width / 2 - window.midX) * metres) + lens.above * (Double(window.midY - size.height / 2) * metres)
        eye = shot.centre + lens.toEye * far + aside
        angle = 2 * atan(Double(size.height) / 2 * metres / far) * 180 / .pi
    }

    /// A window the figure can really be shown in, whatever the screen has said about it so far.
    public static func window(_ window: CGRect, of size: CGSize) -> CGRect {
        // Before the player has been on the screen, for example when a session comes back from the disk and waits.
        let free = window.isEmpty || !window.isUsable ? CGRect(x: 0, y: size.height * 0.2, width: size.width, height: size.height * 0.45) : window
        // Where words leave next to nothing it still has a size, and stands behind them.
        return free.insetBy(dx: min(0, (free.width - 90) / 2), dy: min(0, (free.height - 90) / 2))
    }
}

extension CGRect {
    public var isUsable: Bool { minX.isFinite && minY.isFinite && width.isFinite && height.isFinite }
}
