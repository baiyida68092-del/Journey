#if os(macOS)
import CoreGraphics
import Metal
import simd

/// Sample just the displayed thumbnail. The shader emits points directly from
/// texture coordinates, without a per-frame vertex buffer or a depth inference.
final class GalleryGrainRenderer {
    static let shared = GalleryGrainRenderer()
    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let light: MTLRenderPipelineState
    private let grains: MTLRenderPipelineState

    private struct Uniforms {
        var view: SIMD4<Float>        // size in points, scale, time
        var tile: SIMD4<Float>        // visible rounded rect
        var image: SIMD4<Float>       // uncropped aspect-fill image rect
        var cursor: SIMD4<Float>      // pointer, charge, burst
        var grid: SIMD4<Float>        // grid dimensions, corner radius, fade
        var trailCount: SIMD4<Float>  // active trace samples
    }

    private init?() {
        guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue(),
              let lib = gpu.makeDefaultLibrary() else { return nil }
        func pipeline(_ vertex: String, _ fragment: String) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: vertex)
            d.fragmentFunction = lib.makeFunction(name: fragment)
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one
            a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? gpu.makeRenderPipelineState(descriptor: d)
        }
        guard let light = pipeline("galleryAperture", "galleryGlow"),
              let grains = pipeline("galleryGrains", "gallerySpark") else { return nil }
        device = gpu
        self.queue = queue
        self.light = light
        self.grains = grains
    }

    func texture(for image: CGImage) -> MTLTexture? {
        let scale = min(1, 384 / CGFloat(max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * scale)), h = max(1, Int(CGFloat(image.height) * scale))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data else { return nil }
        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w,
                                                                   height: h, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        return texture
    }

    func encode(target: GalleryHoverTarget, texture: MTLTexture, point: CGPoint, frame: GalleryDwell.Frame,
                trail: [SIMD4<Float>], time: Double, size: CGSize, scale: CGFloat,
                pass: MTLRenderPassDescriptor) -> MTLCommandBuffer? {
        guard size.width > 0, size.height > 0, let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        func vector(_ rect: CGRect) -> SIMD4<Float> {
            SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height))
        }
        let tile = target.rect
        let pitch = max(2.15, max(tile.width, tile.height) / 238)
        let cols = max(1, Int(tile.width / pitch)), rows = max(1, Int(tile.height / pitch))
        var uniforms = Uniforms(
            view: SIMD4(Float(size.width), Float(size.height), Float(scale), Float(time)),
            tile: vector(tile), image: vector(target.imageRect),
            cursor: SIMD4(Float(point.x), Float(point.y), frame.charge, frame.burst),
            grid: SIMD4(Float(cols), Float(rows), Float(target.radius), frame.opacity),
            trailCount: SIMD4(Float(trail.count), Float(GalleryDwell.trailLife), 0, 0))
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setVertexTexture(texture, index: 0)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setRenderPipelineState(light)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(grains)
        // Metal requires a bound buffer even when the shader has no trail to read.
        (trail.isEmpty ? [.zero] : trail).withUnsafeBytes {
            encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1)
        }
        encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: cols * rows + trail.count * 12)
        encoder.endEncoding()
        return command
    }
}
#endif
