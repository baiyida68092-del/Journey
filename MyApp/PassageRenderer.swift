#if os(macOS)
import CoreGraphics
import Foundation
import Metal

nonisolated enum PassageFailure: LocalizedError {
    case renderer, photo, export
    var errorDescription: String? {
        switch self {
        case .renderer: "无法创建空间画面"
        case .photo: "无法读取这张照片"
        case .export: "短片未能保存，请检查可用空间后重试。"
        }
    }
}

/// Pipelines and the command queue are shared. Each destination owns its own depth attachment.
nonisolated final class PassageRenderer: Sendable {
    static let shared: PassageRenderer? = try? PassageRenderer()

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let light: MTLRenderPipelineState
    private let surface: MTLRenderPipelineState
    private let grains: MTLRenderPipelineState
    private let zTest: MTLDepthStencilState
    private let transparent: MTLDepthStencilState

    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(), let lib = device.makeDefaultLibrary() else {
            throw PassageFailure.renderer
        }
        self.device = device
        self.queue = queue

        func pipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: vertex)
            desc.fragmentFunction = lib.makeFunction(name: fragment)
            desc.depthAttachmentPixelFormat = .depth32Float
            let attachment = desc.colorAttachments[0]!
            attachment.pixelFormat = .bgra8Unorm
            attachment.isBlendingEnabled = true
            attachment.sourceRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try device.makeRenderPipelineState(descriptor: desc)
        }
        light = try pipeline("passageBackdrop", "passageLight")
        surface = try pipeline("passageMesh", "passageTexture")
        grains = try pipeline("passagePoints", "passageGrainLight")
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true
        guard let state = device.makeDepthStencilState(descriptor: depth) else { throw PassageFailure.renderer }
        zTest = state
        // A faint particle edge must not block the next translucent grain.
        depth.isDepthWriteEnabled = false
        guard let overlay = device.makeDepthStencilState(descriptor: depth) else { throw PassageFailure.renderer }
        transparent = overlay
    }

    func encode(scene: PassageScene, frame: PassageFrame, pass: MTLRenderPassDescriptor,
                viewport: MTLViewport? = nil) -> MTLCommandBuffer? {
        guard let command = queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        if let viewport { encoder.setViewport(viewport) }
        var f = frame
        if f.geometry.z == 0 {
            f.detail.x = 1
            f.detail.y = 1
        }
        encoder.setVertexBytes(&f, length: MemoryLayout<PassageFrame>.stride, index: 0)
        encoder.setFragmentBytes(&f, length: MemoryLayout<PassageFrame>.stride, index: 0)
        encoder.setFragmentTexture(scene.atmosphere, index: 2)
        encoder.setRenderPipelineState(light)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        encoder.setDepthStencilState(zTest)
        encoder.setVertexTexture(scene.color, index: 0)
        encoder.setVertexTexture(scene.disparity, index: 1)
        encoder.setFragmentTexture(scene.color, index: 0)
        encoder.setFragmentTexture(scene.disparity, index: 1)
        encoder.setRenderPipelineState(surface)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: Int(f.detail.x * f.detail.y) * 6)
        if f.geometry.w > 0.002 {
            encoder.setDepthStencilState(transparent)
            encoder.setRenderPipelineState(grains)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Int(f.viewport.z * f.viewport.w))
        }
        encoder.endEncoding()
        return command
    }
}

nonisolated struct PassageArtwork: Sendable {
    let renderer: PassageRenderer
    let scene: PassageScene

    static func load(photo: JourneyPhoto, source: JourneyImageSource, recipe: PhotoRecipe) async throws -> Self {
        guard let image = await PhotoProcessor.shared.render(source: source, recipe: recipe,
                                                              limit: 2160, allowHDR: false) else {
            throw PassageFailure.photo
        }
        try Task.checkCancellation()
        let depth = await JourneyDepth.shared.depth(for: photo, source: source, image: image)
        try Task.checkCancellation()
        return try await make(image: image, depth: depth)
    }

    static func make(image: CGImage, depth: CGImage?) async throws -> Self {
        // CG conversion and first-use pipeline compilation stay off the UI thread.
        let result = try await Task.detached(priority: .userInitiated) {
            guard let renderer = PassageRenderer.shared,
                  let scene = PassageScene(device: renderer.device, image: image, depth: depth) else {
                throw PassageFailure.renderer
            }
            return Self(renderer: renderer, scene: scene)
        }.value
        try Task.checkCancellation()
        return result
    }
}
#endif
