#if os(macOS)
import CoreGraphics
import Foundation
import Metal
import simd

/// Normalized travel. At zero the original camera sees every sample at its source pixel.
nonisolated struct PassagePose: Sendable {
    static let cloud: Float = 0.43
    var travel: Float = 0
    var anchor = SIMD2<Float>(0.5, 0.5)
    var orbit = SIMD2<Float>.zero
    var time: Float = 0
    var pointer = SIMD2<Float>(-2, -2)
    var touch: Float = 0
    var arrival: Float = 0
    var depthBlend: Float = 1
    var reduced = false

    static func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let u = min(1, max(0, (x - a) / (b - a)))
        return u * u * (3 - 2 * u)
    }

    /// A closed path for the interactive replay and the exported movie.
    static func film(at fraction: Float, anchor: SIMD2<Float>, orbit: SIMD2<Float>) -> Self {
        let u = min(1, max(0, fraction))
        let t = cloud * ease(0.025, 0.31, u) + (1 - cloud) * ease(0.32, 0.66, u)
            - (1 - cloud) * ease(0.71, 0.89, u) - cloud * ease(0.86, 0.995, u)
        var frame = Self(travel: max(0, min(1, t)), anchor: anchor, orbit: orbit, time: u * 8)
        frame.orbit += SIMD2(sin(2 * .pi * u) * 0.23, -sin(4 * .pi * u) * 0.075)
        return frame
    }
}

// Matching layout in Passage.metal. Matrices, never photo buffers, change with the camera.
nonisolated struct PassageFrame {
    var projection: simd_float4x4
    var geometry: SIMD4<Float>    // half extents at unit depth, inverse depth gain, point exposure
    var viewport: SIMD4<Float>    // pixel and point grid dimensions
    var focus: SIMD4<Float>       // focus UV, travel, time
    var pointer: SIMD4<Float>     // cursor UV, strength, motion
    var detail: SIMD4<Float>      // mesh resolution, arrival pulse, light scale

    init(pose: PassagePose, photoAspect: Float, size: CGSize, hasDepth: Bool, presentation: Bool = true) {
        let w = Float(max(1, size.width)), h = Float(max(1, size.height))
        let aspect = w / h
        let ratio = photoAspect / aspect
        let t = min(1, max(0, pose.travel))
        let reveal = PassagePose.ease(0, PassagePose.cloud, t)
        let entry = PassagePose.ease(PassagePose.cloud, 1, t)
        let particles = reveal * (1 - PassagePose.ease(0.52, 0.98, t))
        let depthWeight = hasDepth ? PassagePose.ease(0, 1, pose.depthBlend) : 0
        let gain = (0.89 - entry * 0.29) * reveal * depthWeight
        let extent = SIMD2<Float>(min(1, ratio), min(1, 1 / ratio)) * (presentation ? 0.785 : 0.84)
        let lens: Float = 1.86
        let half = extent * SIMD2(aspect, 1) / lens

        // Unproject the source onto rays, then move the eye along the chosen ray.
        // Increasing the focal length alone would move near and far surfaces equally.
        let advance: Float = (0.23 + 0.15 * depthWeight) * entry
        let fitZoom = min(2.26, max(1.18, 1.05 / max(0.1, min(extent.x, extent.y))))
        let zoom = 1 + (fitZoom - 1) * entry
        let edgeLimit = simd_max(SIMD2<Float>.zero,
                                 1 - SIMD2<Float>(repeating: 0.83) / (extent * zoom * (1 + 0.25 * entry)))
        let target = (pose.anchor - 0.5) * SIMD2<Float>(2, -2)
        let aim = simd_clamp(target + pose.orbit * SIMD2(0.46, 0.35), -edgeLimit, edgeLimit)
        let ray = half * aim * entry
        let pivot = SIMD3<Float>(ray, 1)
        let sweep = (pose.reduced || !hasDepth ? 0 : Float(0.172)) * particles
        let side = depthWeight * (pose.orbit.x * (0.38 - 0.32 * entry) * reveal + sweep) * min(1, photoAspect)
        let lift: Float = depthWeight * (pose.orbit.y * (0.24 - 0.19 * entry) * reveal + (pose.reduced ? 0 : 0.038 * particles))
        let eye = SIMD3<Float>(ray * advance, advance) + SIMD3(side, lift, 0)
        let forward = simd_normalize(pivot - eye)
        let right = simd_normalize(simd_cross(SIMD3<Float>(0, 1, 0), forward))
        let up = simd_cross(forward, right)
        let offset = (presentation ? Float(0.055) : 0) * (1 - entry)
        // Positive camera Z, Metal depth range [0,1].
        let rx = right * (lens * zoom / aspect)
        let ry = up * (lens * zoom) + offset * forward
        let rz = forward * 1.018
        projection = simd_float4x4(rows: [
            SIMD4(rx, -simd_dot(rx, eye)), SIMD4(ry, -simd_dot(ry, eye)),
            SIMD4(rz, -simd_dot(rz, eye) - 0.055), SIMD4(forward, -simd_dot(forward, eye))
        ])
        geometry = SIMD4(half.x, half.y, gain, particles)
        // Keep pixel spacing approximately square in both orientations.
        let proportions = SIMD2<Float>(min(1, photoAspect), min(1, 1 / photoAspect))
        let grid = simd_max(SIMD2<Float>(repeating: 24), floor(proportions * min(620, max(300, max(w, h) * 0.26))))
        viewport = SIMD4(w, h, grid.x, grid.y)
        focus = SIMD4(pose.anchor.x, pose.anchor.y, t, pose.time)
        pointer = SIMD4(pose.pointer.x, pose.pointer.y, pose.touch, pose.reduced ? 0 : 1)
        let mesh = simd_max(SIMD2<Float>(repeating: 12), floor(proportions * 256))
        detail = SIMD4(mesh.x, mesh.y, pose.reduced ? 0 : pose.arrival, min(2, max(0.65, h / 940)))
    }

    func project(_ uv: SIMD2<Float>, depth: Float) -> SIMD3<Float> {
        let distance = 1 / (1 + (depth - 0.5) * geometry.z)
        let xy = (uv - 0.5) * SIMD2<Float>(2, -2) * SIMD2(geometry.x, geometry.y) * distance
        let clip = projection * SIMD4<Float>(xy.x, xy.y, distance, 1)
        return SIMD3(clip.x / clip.w * 0.5 + 0.5, 0.5 - clip.y / clip.w * 0.5, clip.w)
    }
}

/// Immutable textures are shared by the visible canvas and the optional movie writer.
nonisolated struct PassageScene: @unchecked Sendable {
    let color: MTLTexture
    let disparity: MTLTexture
    let atmosphere: MTLTexture
    let aspect: Float
    let hasDepth: Bool
    private let samples: [UInt8]
    private let dimensions: SIMD2<Int>

    init?(device: MTLDevice, image: CGImage, depth: CGImage?) {
        guard image.width > 0, image.height > 0 else { return nil }
        aspect = Float(image.width) / Float(image.height)
        let sx = min(1, aspect), sy = min(1, 1 / aspect)
        let width = max(2, Int(sx * 512)), height = max(2, Int(sy * 512))
        dimensions = SIMD2(width, height)
        hasDepth = depth != nil

        func raster(_ source: CGImage?, width: Int, height: Int, gray: Bool = false) -> [UInt8]? {
            let row = width * (gray ? 1 : 4)
            var pixels = [UInt8](repeating: gray ? 128 : 0, count: row * height)
            guard let source else { return pixels }
            let space = gray ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!
            let alpha: CGImageAlphaInfo = gray ? .none : .premultipliedLast
            let ok = pixels.withUnsafeMutableBytes { bytes in
                guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: row, space: space,
                                          bitmapInfo: alpha.rawValue) else { return false }
                ctx.interpolationQuality = .high
                ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return ok ? pixels : nil
        }

        func texture(_ data: [UInt8], _ w: Int, _ h: Int, gray: Bool = false) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: gray ? .r8Unorm : .rgba8Unorm, width: w, height: h, mipmapped: false)
            descriptor.usage = .shaderRead
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
            data.withUnsafeBytes { bytes in
                texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                                withBytes: bytes.baseAddress!, bytesPerRow: w * (gray ? 1 : 4))
            }
            return texture
        }

        guard let rgba = raster(image, width: image.width, height: image.height),
              let photo = texture(rgba, image.width, image.height),
              let map = raster(depth, width: width, height: height, gray: true),
              let z = texture(map, width, height, gray: true),
              let glow = raster(image, width: 6, height: 6),
              let light = texture(glow, 6, 6) else { return nil }
        color = photo
        disparity = z
        atmosphere = light
        samples = map
    }

    /// Project a coarse depth grid only on click, picking the near surface at overlaps.
    func pick(_ point: SIMD2<Float>, frame: PassageFrame) -> SIMD2<Float>? {
        var best = Float.greatestFiniteMagnitude
        var result: SIMD2<Float>?
        let w = dimensions.x, h = dimensions.y
        let ratio = frame.viewport.x / frame.viewport.y
        for y in stride(from: 0, to: h, by: 4) {
            for x in stride(from: 0, to: w, by: 4) {
                let uv = SIMD2((Float(x) + 0.5) / Float(w), (Float(y) + 0.5) / Float(h))
                let q = frame.project(uv, depth: Float(samples[y * w + x]) / 255)
                guard q.z > 0.05 else { continue }
                let delta = SIMD2((q.x - point.x) * ratio, q.y - point.y)
                let distance = simd_length_squared(delta)
                let score = distance + 0.00034 * q.z
                if distance < 0.003, score < best { best = score; result = uv }
            }
        }
        return result
    }
}
#endif
