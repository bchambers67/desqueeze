import Foundation

/// A size in image pixels. Integer on purpose: these are counts, not lengths.
public struct PixelSize: Equatable, Sendable, Codable {
    public var width: Int
    public var height: Int
    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// An anamorphic correction.
///
/// A lens on its side squeezes the other way, so a correction either widens
/// the frame by `factor` (horizontal, the usual case) or makes it taller by
/// `factor` (vertical, for a squeeze that took height away). The other
/// dimension is left alone.
public struct Squeeze: Equatable, Sendable {
    /// Which dimension the lens squeezed, and so which the correction stretches.
    public enum Axis: String, CaseIterable, Sendable {
        case horizontal, vertical
    }

    public let factor: Double
    public let axis: Axis
    public init(factor: Double, axis: Axis = .horizontal) {
        self.factor = factor
        self.axis = axis
    }

    public func outputSize(for source: PixelSize) -> PixelSize {
        switch axis {
        case .horizontal: PixelSize(width: Int((Double(source.width) * factor).rounded()), height: source.height)
        case .vertical:   PixelSize(width: source.width, height: Int((Double(source.height) * factor).rounded()))
        }
    }

    /// Width over height of the corrected frame.
    public func aspectRatio(for source: PixelSize) -> Double {
        let out = outputSize(for: source)
        return Double(out.width) / Double(out.height)
    }

    /// What the correction does to a picture's width-over-height: it is
    /// multiplied by this. The factor for a horizontal squeeze, its inverse
    /// for a vertical one.
    public var aspectMultiplier: Double {
        switch axis {
        case .horizontal: factor
        case .vertical:   1 / factor
        }
    }

    /// The name a photo saved at this correction is given when it has no name
    /// of its own: `desqueeze_1.50x.jpg`, with a `v` before a vertical factor.
    public var outputFileName: String {
        let factor = String(format: "%.2f", factor)
        return "desqueeze_\(axis == .vertical ? "v" : "")\(factor)x.jpg"
    }

    /// The span a hand-entered factor is held to. Below 1 is not a de-squeeze;
    /// nothing made squeezes past 2, and 3 leaves room for the unusual.
    public static let typedRange: ClosedRange<Double> = 1.0...3.0

    /// A factor as someone typed it. `nil` when the text is not a number;
    /// clamped to `typedRange` when it is.
    public init?(typed text: String, axis: Axis = .horizontal) {
        let cleaned = text
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned), value.isFinite else { return nil }
        self.factor = min(max(value, Self.typedRange.lowerBound), Self.typedRange.upperBound)
        self.axis = axis
    }
}

/// A plain border around an exported frame, as a print is matted.
///
/// The border is the same width on every side, a fraction of the frame's
/// long edge, so a wide frame and an upright one are matted alike.
public struct Matte: Equatable, Sendable {
    public let fraction: Double
    public init(fraction: Double) { self.fraction = fraction }

    /// The two mattes the app offers: a fiftieth of the long edge, and a
    /// twentieth.
    public static let small = Matte(fraction: 0.02)
    public static let medium = Matte(fraction: 0.05)

    /// The border's width in pixels for a frame of this size.
    public func border(for frame: PixelSize) -> Int {
        Int((Double(max(frame.width, frame.height)) * fraction).rounded())
    }

    /// The frame's size once matted.
    public func outputSize(for frame: PixelSize) -> PixelSize {
        let border = border(for: frame)
        return PixelSize(width: frame.width + border * 2, height: frame.height + border * 2)
    }
}
