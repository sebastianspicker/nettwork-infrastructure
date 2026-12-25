import CoreGraphics

/// Anchors are normalized to the plan image, which is drawn aspect-fit (centred,
/// letterboxed) inside the canvas, so markers and drags map through this rect.
enum FloorPlanCanvasLayout {
    static func imageRect(imageSize: CGSize?, in canvas: CGSize) -> CGRect {
        guard let imageSize, imageSize.width > 0, imageSize.height > 0, canvas.width > 0, canvas.height > 0 else {
            return CGRect(origin: .zero, size: canvas)
        }
        let scale = min(canvas.width / imageSize.width, canvas.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2, width: size.width, height: size.height)
    }

    static let maximumZoom = 4.0

    static func clampedZoom(_ zoom: Double) -> Double { min(max(zoom, 1), maximumZoom) }

    /// Keeps the enlarged plan covering the canvas, so it can never be dragged out of sight.
    static func clampedOffset(_ offset: CGSize, zoom: Double, in canvas: CGSize) -> CGSize {
        let limit = CGSize(width: canvas.width * (zoom - 1) / 2, height: canvas.height * (zoom - 1) / 2)
        return CGSize(
            width: min(max(offset.width, -limit.width), limit.width),
            height: min(max(offset.height, -limit.height), limit.height))
    }
}
