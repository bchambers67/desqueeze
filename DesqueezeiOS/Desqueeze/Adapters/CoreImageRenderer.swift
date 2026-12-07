import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import DesqueezeCore
import UIKit

/// Core Image, fitted to the session's `FrameRenderer` seam.
///
/// Core Image has a filter made for this job. `CILanczosScaleTransform` takes a
/// `scale` and an `aspectRatio`, where aspect ratio is a further horizontal
/// multiplier applied after the uniform scale. Holding `scale` at 1 and passing
/// the squeeze factor as `aspectRatio` widens the frame, leaves its height
/// alone, and reconstructs with Lanczos.
///
/// An actor so that decode and render stay off the main thread and never
/// overlap; the session awaits frames that are already rasterised.
actor CoreImageRenderer: FrameRenderer {

    /// A rasterised frame. `CGImage` is immutable, so handing it across
    /// isolation is safe even though the type predates `Sendable`.
    struct Frame: @unchecked Sendable {
        let image: CGImage
    }

    enum Failure: LocalizedError {
        case undecodable, renderFailed

        var errorDescription: String? {
            switch self {
            case .undecodable:  "That file could not be read as an image."
            case .renderFailed: "The image could not be rendered."
            }
        }
    }

    /// One shared context: building a `CIContext` per render is expensive and
    /// throws away Core Image's cache of compiled kernels.
    ///
    /// Made on first use, not at launch: building it opens the GPU and its
    /// shader cache, which an app showing only its empty screen does not need.
    private lazy var context = CIContext(options: [
        // Linear wide-gamut working space, so resampling does not clip
        // saturated colour on a P3 display.
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) as Any,
    ])
    private let outputSpace = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()

    private func image(from source: Data) throws -> CIImage {
        guard let image = CIImage(data: source, options: [.applyOrientationProperty: true]) else {
            throw Failure.undecodable
        }
        return image
    }

    private func widened(_ image: CIImage, by squeeze: Squeeze) -> CIImage {
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        switch squeeze.axis {
        case .horizontal:
            // Scale held at 1; the aspect ratio alone widens the frame.
            filter.scale = 1
            filter.aspectRatio = Float(squeeze.factor)
        case .vertical:
            // The scale grows both sides by the factor, and the aspect ratio
            // takes the width back to where it was: only the height is stretched.
            filter.scale = Float(squeeze.factor)
            filter.aspectRatio = Float(1 / squeeze.factor)
        }
        return filter.outputImage ?? image
    }

    /// The source's metadata, restated for the corrected frame.
    ///
    /// Core Image writes a frame's properties into the file it encodes, which
    /// is what keeps date, camera, lens and location on a HEIC or RAW source.
    /// (A JPEG source goes one better afterwards: `CaptureMetadata` swaps in
    /// its original Exif block byte for byte, maker notes included.)
    private func metadata(from original: CIImage, size: PixelSize) -> [String: Any] {
        var properties = original.properties
        let width = size.width
        let height = size.height

        // Rotation is baked into the pixels by now; say so, or every viewer
        // rotates the export a second time.
        properties[kCGImagePropertyOrientation as String] = 1
        properties[kCGImagePropertyPixelWidth as String] = width
        properties[kCGImagePropertyPixelHeight as String] = height

        var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        properties[kCGImagePropertyTIFFDictionary as String] = tiff

        var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension as String] = width
        exif[kCGImagePropertyExifPixelYDimension as String] = height
        properties[kCGImagePropertyExifDictionary as String] = exif
        return properties
    }

    // MARK: - FrameRenderer

    func size(of source: Data) async throws -> PixelSize {
        let extent = try image(from: source).extent
        return PixelSize(width: Int(extent.width.rounded()), height: Int(extent.height.rounded()))
    }

    func preview(of source: Data, squeeze: Squeeze, longestEdge: Int) async throws -> Frame {
        var output = widened(try image(from: source), by: squeeze)
        let longest = max(output.extent.width, output.extent.height)
        if longest > CGFloat(longestEdge) {
            let ratio = CGFloat(longestEdge) / longest
            output = output.transformed(by: CGAffineTransform(scaleX: ratio, y: ratio))
        }
        guard let cg = context.createCGImage(output, from: output.extent, format: .RGBA8, colorSpace: outputSpace) else {
            throw Failure.renderFailed
        }
        return Frame(image: cg)
    }

    func export(_ source: Data, squeeze: Squeeze, matte: Matte?) async throws -> Data {
        let original = try image(from: source)
        var output = widened(original, by: squeeze)
        var size = PixelSize(width: Int(output.extent.width.rounded()), height: Int(output.extent.height.rounded()))

        if let matte {
            // The frame set on white paper, the border equal on every side.
            let border = CGFloat(matte.border(for: size))
            let paper = CIImage(color: .white).cropped(to: output.extent.insetBy(dx: -border, dy: -border))
            output = output.composited(over: paper)
            size = matte.outputSize(for: size)
        }

        output = output.settingProperties(metadata(from: original, size: size))
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(of: output, colorSpace: outputSpace, options: [quality: 0.92]) else {
            throw Failure.renderFailed
        }
        return jpeg
    }
}
