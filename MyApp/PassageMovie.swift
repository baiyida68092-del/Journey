#if os(macOS)
import AVFoundation
import CoreVideo
import Foundation
import Metal

/// Render the selected camera path, independent of display refresh, cursor and window chrome.
nonisolated enum PassageMovie {
    static let seconds = 8
    static let fps = 30
    static let frames = seconds * fps

    static func size(for aspect: Float) -> CGSize {
        aspect < 0.9 ? CGSize(width: 1080, height: 1920) : CGSize(width: 1920, height: 1080)
    }

    @concurrent
    static func save(_ artwork: PassageArtwork, anchor: SIMD2<Float>, orbit: SIMD2<Float>,
                     to destination: URL, progress: @MainActor @Sendable (Double) -> Void) async throws {
        let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let size = Self.size(for: artwork.scene.aspect)
        let width = Int(size.width)
        let height = Int(size.height)
        let target = try Target(renderer: artwork.renderer, width: width, height: height)
        let writer = try AVAssetWriter(outputURL: tmp, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000, AVVideoExpectedSourceFrameRateKey: fps]
        ])
        guard writer.canAdd(video) else { throw PassageFailure.export }
        let receiver = writer.inputPixelBufferReceiver(for: video, pixelBufferAttributes: nil)
        try writer.start()
        writer.startSession(atSourceTime: .zero)
        do {
            for i in 0..<frames {
                try Task.checkCancellation()
                let pose = PassagePose.film(at: Float(i) / Float(frames - 1), anchor: anchor, orbit: orbit)
                let frame = PassageFrame(pose: pose, photoAspect: artwork.scene.aspect, size: size,
                                         hasDepth: artwork.scene.hasDepth, presentation: false)
                let output = try autoreleasepool { try target.render(artwork: artwork, frame: frame) }
                let pts = CMTime(value: Int64(i), timescale: Int32(fps))
                let deadline = ContinuousClock.now + .seconds(10)
                while try !receiver.appendImmediately(output, with: pts) {
                    guard writer.status == .writing, ContinuousClock.now < deadline else {
                        throw writer.error ?? PassageFailure.export
                    }
                    try await Task.sleep(for: .milliseconds(4))
                }
                if i % 6 == 0 { await progress(Double(i) / Double(frames)) }
            }
            receiver.finish()
            writer.endSession(atSourceTime: CMTime(value: Int64(seconds), timescale: 1))
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? PassageFailure.export }
        } catch {
            if writer.status == .writing { writer.cancelWriting() }
            throw error
        }
        try Task.checkCancellation()
        // Do not replace an existing destination if the render failed or was cancelled.
        try Data(contentsOf: tmp, options: .mappedIfSafe).write(to: destination, options: .atomic)
        await progress(1)
    }

    private struct Target {
        let cache: CVMetalTextureCache
        let pool: CVMutablePixelBuffer.Pool
        let depth: MTLTexture

        init(renderer: PassageRenderer, width: Int, height: Int) throws {
            let attrs = CVPixelBufferCreationAttributes(
                pixelFormatType: .init(rawValue: kCVPixelFormatType_32BGRA),
                size: .init(width: width, height: height), compatibility: [.metalTexture])
            pool = try CVMutablePixelBuffer.Pool(pixelBufferAttributes: attrs)
            var storage: CVMetalTextureCache?
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float,
                                                               width: width, height: height, mipmapped: false)
            desc.storageMode = .private
            desc.usage = .renderTarget
            guard CVMetalTextureCacheCreate(nil, nil, renderer.device, nil, &storage) == kCVReturnSuccess,
                  let storage, let texture = renderer.device.makeTexture(descriptor: desc) else {
                throw PassageFailure.export
            }
            cache = storage
            depth = texture
        }

        func render(artwork: PassageArtwork, frame: PassageFrame) throws -> CVReadOnlyPixelBuffer {
            let buffer = try pool.makeMutablePixelBuffer()
            try buffer.withUnsafeBuffer { pixels in
                var target: CVMetalTexture?
                guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, pixels, nil, .bgra8Unorm,
                                                                depth.width, depth.height, 0, &target) == kCVReturnSuccess,
                      let target, let texture = CVMetalTextureGetTexture(target) else { throw PassageFailure.export }
                let pass = MTLRenderPassDescriptor()
                pass.colorAttachments[0].texture = texture
                pass.colorAttachments[0].loadAction = .dontCare
                pass.colorAttachments[0].storeAction = .store
                pass.depthAttachment.texture = depth
                pass.depthAttachment.loadAction = .clear
                pass.depthAttachment.clearDepth = 1
                pass.depthAttachment.storeAction = .dontCare
                guard let command = artwork.renderer.encode(scene: artwork.scene, frame: frame, pass: pass) else {
                    throw PassageFailure.export
                }
                command.commit()
                withExtendedLifetime(target) { command.waitUntilCompleted() }
                guard command.status == .completed else { throw command.error ?? PassageFailure.export }
            }
            return CVReadOnlyPixelBuffer(buffer)
        }
    }
}
#endif
