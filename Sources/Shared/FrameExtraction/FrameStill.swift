import AetherEngine
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A frame ready to be saved, in the video's own colour space where the engine hands that frame over
/// (AetherPlayer#22).
struct FrameStill: @unchecked Sendable {
    enum Format: String, CaseIterable {
        /// 10-bit HEIC in BT.2100 PQ or HLG.
        case heicHDR
        /// 16-bit PNG in BT.2100. macOS names the transfer in the file (the `cICP` chunk of the third PNG
        /// edition), so Preview and Photos show it as HDR. Lossless, about four times the HEIC's size.
        case pngHDR
        case png

        var type: UTType { self == .heicHDR ? .heic : .png }

        /// Format names, the same in every language.
        var label: String {
            switch self {
            case .heicHDR: "HEIC (HDR)"
            case .pngHDR: "PNG (HDR)"
            case .png: "PNG (SDR)"
            }
        }
    }

    /// The first is the default.
    let formats: [Format]
    /// sRGB, 8 bits. What is left of a frame the engine had to decode again, Dolby Vision above all.
    private let image: CGImage
    private let buffer: CVPixelBuffer?
    private let colorSpace: CGColorSpace?

    init(_ frame: CapturedFrame) { self.init(image: frame.image, buffer: frame.pixelBuffer) }

    init(image: CGImage, buffer: CVPixelBuffer?) {
        self.image = image
        self.buffer = buffer
        colorSpace = buffer.flatMap(Self.colorSpace)
        let isHDR = colorSpace.map(CGColorSpaceUsesITUR_2100TF) ?? false
        formats = isHDR ? [.heicHDR, .pngHDR, .png] : [.png]
    }

    /// Encodes the frame. A 4K one takes a while, so not on the main actor.
    func data(as format: Format) -> Data? {
        guard let buffer, let colorSpace else { return Self.png(of: image) }
        if format == .png, formats.contains(.pngHDR) { return Self.png(of: image) }
        let picture = Self.squarePixels(CIImage(cvPixelBuffer: buffer), of: buffer)
        let context = CIContext(options: [.cacheIntermediates: false])
        guard format != .heicHDR else {
            let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            return try? context.heif10Representation(of: picture, colorSpace: colorSpace, options: [quality: 0.95])
        }
        let deep = Self.bitsPerComponent(buffer) > 8
        return context.pngRepresentation(of: picture, format: deep ? .RGBA16 : .RGBA8, colorSpace: colorSpace)
    }

    private static func png(of image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    private static func colorSpace(of buffer: CVPixelBuffer) -> CGColorSpace? {
        guard let attachments = CVBufferCopyAttachments(buffer, .shouldPropagate) else { return nil }
        return CVImageBufferCreateColorSpaceFromAttachments(attachments)?.takeRetainedValue()
    }

    private static func bitsPerComponent(_ buffer: CVPixelBuffer) -> Int {
        let format = CVPixelFormatDescriptionCreateWithPixelFormatType(nil, CVPixelBufferGetPixelFormatType(buffer))
        return (format as? [CFString: Any])?[kCVPixelFormatBitsPerComponent] as? Int ?? 8
    }

    /// The width stays, the height follows the pixel aspect, as in the engine's own image.
    private static func squarePixels(_ picture: CIImage, of buffer: CVPixelBuffer) -> CIImage {
        guard let aspect = CVBufferCopyAttachment(buffer, kCVImageBufferPixelAspectRatioKey, nil) as? [CFString: Any],
              let across = aspect[kCVImageBufferPixelAspectRatioHorizontalSpacingKey] as? Double,
              let down = aspect[kCVImageBufferPixelAspectRatioVerticalSpacingKey] as? Double,
              across > 0, down > 0, across != down else { return picture }
        let height = (picture.extent.height * down / across).rounded()
        let scaled = picture.transformed(by: CGAffineTransform(scaleX: 1, y: height / picture.extent.height),
                                         highQualityDownsample: true)
        return scaled.cropped(to: CGRect(x: 0, y: 0, width: picture.extent.width, height: height))
    }
}
