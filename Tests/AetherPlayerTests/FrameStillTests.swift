import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Testing
@testable import AetherPlayer

/// What a saved frame carries once it is a file (AetherPlayer#22), read back through ImageIO.
struct FrameStillTests {

    /// A flat grey 10-bit or 8-bit frame, tagged the way the engine tags the ones it hands over.
    private func frame(transfer: CFString, primaries: CFString, matrix: CFString, tenBit: Bool,
                       luma: UInt16, aspect: (Int, Int)? = nil) throws -> CVPixelBuffer {
        let format = tenBit ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, 64, 48, format, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        for plane in 0..<2 {
            let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, plane))
            let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
            let value = plane == 0 ? luma : 512
            for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
                for x in 0..<64 {
                    if tenBit {
                        base.storeBytes(of: value << 6, toByteOffset: y * row + x * 2, as: UInt16.self)
                    } else {
                        base.storeBytes(of: UInt8(value >> 2), toByteOffset: y * row + x, as: UInt8.self)
                    }
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, transfer, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, primaries, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate)
        if let aspect {
            CVBufferSetAttachment(buffer, kCVImageBufferPixelAspectRatioKey,
                                  [kCVImageBufferPixelAspectRatioHorizontalSpacingKey: aspect.0,
                                   kCVImageBufferPixelAspectRatioVerticalSpacingKey: aspect.1] as CFDictionary, .shouldPropagate)
        }
        return buffer
    }

    private func hdrFrame(_ transfer: CFString) throws -> CVPixelBuffer {
        try frame(transfer: transfer, primaries: kCVImageBufferColorPrimaries_ITU_R_2020,
                  matrix: kCVImageBufferYCbCrMatrix_ITU_R_2020, tenBit: true, luma: 600)
    }

    private func sdrFrame(aspect: (Int, Int)? = nil) throws -> CVPixelBuffer {
        try frame(transfer: kCVImageBufferTransferFunction_ITU_R_709_2, primaries: kCVImageBufferColorPrimaries_ITU_R_709_2,
                  matrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2, tenBit: false, luma: 500, aspect: aspect)
    }

    /// Stands in for the engine's own sRGB image.
    private func engineImage() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        return try #require(context.makeImage())
    }

    private func read(_ data: Data?) throws -> (type: String, image: CGImage) {
        let data = try #require(data)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return (try #require(CGImageSourceGetType(source)) as String, try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
    }

    @Test(arguments: [true, false])
    func hdrStaysHDR(pq: Bool) throws {
        let transfer = pq ? kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ : kCVImageBufferTransferFunction_ITU_R_2100_HLG
        let still = FrameStill(image: try engineImage(), buffer: try hdrFrame(transfer))
        #expect(still.formats == [.heicHDR, .pngHDR, .png])

        let heic = try read(still.data(as: .heicHDR))
        #expect(heic.type == "public.heic")
        #expect(heic.image.bitsPerComponent == 10)
        let heicSpace = try #require(heic.image.colorSpace)
        #expect(CGColorSpaceUsesITUR_2100TF(heicSpace))

        let png = try read(still.data(as: .pngHDR))
        #expect(png.type == "public.png")
        #expect(png.image.bitsPerComponent == 16)
        let pngSpace = try #require(png.image.colorSpace)
        #expect(CGColorSpaceUsesITUR_2100TF(pngSpace))

        let sdr = try read(still.data(as: .png))
        #expect(sdr.image.bitsPerComponent == 8)
        #expect(sdr.image.colorSpace?.name == CGColorSpace.sRGB)
    }

    @Test func sdrKeepsTheVideosColourSpace() throws {
        let still = FrameStill(image: try engineImage(), buffer: try sdrFrame())
        #expect(still.formats == [.png])
        let png = try read(still.data(as: .png))
        #expect(png.image.bitsPerComponent == 8)
        #expect(png.image.width == 64 && png.image.height == 48)
        #expect(png.image.colorSpace?.name != CGColorSpace.sRGB)
    }

    @Test func nonSquarePixelsKeepTheWidth() throws {
        let still = FrameStill(image: try engineImage(), buffer: try sdrFrame(aspect: (4, 3)))
        let png = try read(still.data(as: .png))
        #expect(png.image.width == 64 && png.image.height == 36)
    }

    @Test func aFrameDecodedAgainIsAnSDRPNG() throws {
        let still = FrameStill(image: try engineImage(), buffer: nil)
        #expect(still.formats == [.png])
        #expect(try read(still.data(as: .png)).image.width == 64)
    }

    @Test func theNameFitsTheFileSystem() {
        #expect(snapshotFilename(movieName: "a/b.mkv", at: 754) == "a-b @ 12.34.png")
        let long = snapshotFilename(movieName: String(repeating: "映画", count: 60) + ".mkv", at: 754, type: .heic)
        #expect(long.utf8.count <= 255 && long.hasSuffix("画 @ 12.34.heic"))
    }

    @Test func theNameEndsInTheFormat() {
        #expect(snapshotFilename(movieName: "Film.mkv", at: 754, type: FrameStill.Format.heicHDR.type) == "Film @ 12.34.heic")
        #expect(snapshotFilename(movieName: "Film.mkv", at: 754, type: FrameStill.Format.pngHDR.type) == "Film @ 12.34.png")
    }
}
