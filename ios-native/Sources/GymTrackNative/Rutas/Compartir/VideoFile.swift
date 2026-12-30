// Arma el MP4 (H.264, 1080×1920, 30 cuadros por segundo) cuadro por cuadro.
import AVFoundation
import UIKit

struct ShareError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

final class VideoFile: @unchecked Sendable {
    static let fps = 30
    let url: URL
    private let writer: AVAssetWriter, input: AVAssetWriterInput, pixels: AVAssetWriterInputPixelBufferAdaptor
    private let w = Int(Lienzo.W), h = Int(Lienzo.H)

    init(_ url: URL, seconds: Double) throws {
        self.url = url
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: seconds > 30 ? 9_000_000 : 12_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                                              AVVideoExpectedSourceFrameRateKey: Self.fps, AVVideoMaxKeyFrameIntervalKey: Self.fps * 2],
        ])
        input.expectsMediaDataInRealTime = false
        pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](), kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw ShareError("Este teléfono no puede hacer el video.") }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ShareError("No se pudo empezar el video.") }
        writer.startSession(atSourceTime: .zero)
    }

    // Dibuja y agrega el cuadro i. Espera si el teléfono va atrasado.
    func add(_ i: Int, _ draw: (CGContext) -> Void) async throws {
        var waits = 0
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? ShareError("El video se cortó.") }
            waits += 1
            if waits > 3000 { throw ShareError("El video se quedó trabado.") }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        try Task.checkCancellation()
        try autoreleasepool {
            guard let pool = pixels.pixelBufferPool else { throw writer.error ?? ShareError("El video se cortó.") }
            var made: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
            guard let b = made else { throw ShareError("No alcanzó la memoria para el video.") }
            CVPixelBufferLockBaseAddress(b, [])
            guard let c = CGContext(data: CVPixelBufferGetBaseAddress(b), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(b),
                                    space: Lienzo.space, bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue) else {
                CVPixelBufferUnlockBaseAddress(b, [])
                throw ShareError("No alcanzó la memoria para el video.")
            }
            Lienzo.flip(c, Double(h))
            draw(c)
            CVPixelBufferUnlockBaseAddress(b, [])
            guard pixels.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(Self.fps))) else { throw writer.error ?? ShareError("El video se cortó.") }
        }
    }
    func finish() async throws {
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ShareError("El video se cortó.") }
    }
    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
        try? FileManager.default.removeItem(at: url)
    }

    // El video plano entero, fuera de la pantalla.
    static func flat(_ art: FlatArt, seconds: Double, to url: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let file = try VideoFile(url, seconds: seconds), total = Int((seconds * Double(fps)).rounded())
        do {
            for i in 0..<total {
                try await file.add(i) { art.draw($0, Double(i) / Double(fps), seconds: seconds) }
                if i % 5 == 4 { progress(Double(i + 1) / Double(total)) }
            }
            try await file.finish()
        } catch { file.cancel(); throw error }
    }
}
