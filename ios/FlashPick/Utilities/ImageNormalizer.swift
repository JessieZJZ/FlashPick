import UIKit

/// iOS counterpart of Android `BitmapLoader`: bakes EXIF orientation into pixels,
/// caps the longest edge and optionally mirrors (front camera), so the canvas,
/// the normalized boxes and the image sent to the model all share one coordinate space.
enum ImageNormalizer {
    static let maxDisplayEdge: CGFloat = 1280

    static func normalized(_ image: UIImage, mirrorHorizontal: Bool = false, maxEdge: CGFloat = maxDisplayEdge) -> UIImage {
        let size = image.size  // already orientation-corrected
        guard size.width > 0, size.height > 0 else { return image }

        let longest = max(size.width, size.height)
        let scale = longest > maxEdge ? maxEdge / longest : 1
        let needsRedraw = image.imageOrientation != .up || scale < 0.999 || mirrorHorizontal || image.scale != 1
        guard needsRedraw else { return image }

        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { ctx in
            if mirrorHorizontal {
                ctx.cgContext.translateBy(x: target.width, y: 0)
                ctx.cgContext.scaleBy(x: -1, y: 1)
            }
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    static func downscaled(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        normalized(image, mirrorHorizontal: false, maxEdge: maxEdge)
    }
}
