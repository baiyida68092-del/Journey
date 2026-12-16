import CoreGraphics
import Foundation
import Metal
import MetalKit
import simd
import SwiftUI

#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

// MARK: - GPU Buffer Structs (64-byte exact match with PointCloudUniverse.metal)

struct UniversePointVertex {
    var lx: Float
    var ly: Float
    var lz: Float
    var bx: Float
    var by: Float
    var bz: Float
    var nx: Float
    var ny: Float
    var nz: Float
    var edgeConfidence: Float
    var r: Float
    var g: Float
    var b: Float
    var a: Float
    var clusterIndex: Float
    var seed: Float
}

struct ClusterUniform {
    var restPosScale: SIMD4<Float>
    var universePosScale: SIMD4<Float>
    var orientationParams: SIMD4<Float> // yaw, pitch, depthRelief, focusWeight
    var visualParams: SIMD4<Float>      // alphaMultiplier, highlightPulse, isAIDepth, worldSplatPitch
}

struct UniverseUniforms {
    var viewProjection: simd_float4x4
    var cameraPosTime: SIMD4<Float>
    var explosionParams: SIMD4<Float>   // explosionProgress, shockwaveEnergy, focalPixels, focalDistance
    var styleParams: SIMD4<Float>       // originalPeekBlend, reduceMotion, clusterCount, dprScale
}

// MARK: - Architectural 3D Gallery Ribbon Layout & Matrix Math

nonisolated enum SpatialUniverseGeometry {
    static let maxClusters = 36

    struct ClusterPlacement: Sendable {
        let restPos: SIMD3<Float>
        let restScale: Float
        let universePos: SIMD3<Float>
        let universeScale: Float
        let yaw: Float
        let pitch: Float
    }

    struct BuiltCluster: Sendable {
        let vertices: [UniversePointVertex]
        let worldSplatPitch: Float
    }

    /// Places photos along a graceful sweeping architectural 3D gallery ribbon (panoramic S-curve corridor),
    /// giving fluid spatial continuity and clear neighboring depth cues without feeling like a cartoonish star galaxy.
    static func placements(count: Int, focusedIndex: Int) -> [ClusterPlacement] {
        guard count > 0 else { return [] }
        let cols = max(2, Int(ceil(sqrt(Double(count)))))
        let rows = max(1, Int(ceil(Double(count) / Double(cols))))

        return (0..<count).map { idx in
            // Tightly assembled 2D sheet prior to explosion
            let col = idx % cols
            let row = idx / cols
            let restX = (Float(col) - Float(cols - 1) * 0.5) * 0.78
            let restY = (Float(rows - 1) * 0.5 - Float(row)) * 0.62
            let restZ: Float = idx == focusedIndex ? 0.12 : -0.05 * Float(abs(idx - focusedIndex))

            // Sweeping 3D exhibition corridor:
            // Intentional alternating lateral rhythm + calm elevation wave + generous Z depth separation
            let t = Float(idx)
            let ux = sin(t * 0.92) * 1.88
            let uy = cos(t * 0.68 + 0.4) * 0.44
            let uz = -t * 3.05

            // Gently turn each 3D sculpture inward toward the viewer's flight path for immediate sculptural poise
            let yaw = -cos(t * 0.92) * 0.22
            let pitch = -sin(t * 0.68 + 0.4) * 0.05

            return ClusterPlacement(
                restPos: SIMD3(restX, restY, restZ),
                restScale: idx == focusedIndex ? 0.96 : 0.58,
                universePos: SIMD3(ux, uy, uz),
                universeScale: 1.72,
                yaw: yaw,
                pitch: pitch
            )
        }
    }

    static func perspectiveMatrix(fovYRadians: Float, aspect: Float, nearZ: Float, farZ: Float) -> simd_float4x4 {
        let ys = 1.0 / tan(fovYRadians * 0.5)
        let xs = ys / max(0.1, aspect)
        let zs = farZ / (nearZ - farZ)
        return simd_float4x4(columns: (
            SIMD4(xs, 0, 0, 0),
            SIMD4(0, ys, 0, 0),
            SIMD4(0, 0, zs, -1),
            SIMD4(0, 0, zs * nearZ, 0)
        ))
    }

    static func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float>) -> simd_float4x4 {
        let zAxis = simd_normalize(eye - target)
        let xAxis = simd_normalize(simd_cross(up, zAxis))
        let yAxis = simd_cross(zAxis, xAxis)
        return simd_float4x4(columns: (
            SIMD4(xAxis.x, yAxis.x, zAxis.x, 0),
            SIMD4(xAxis.y, yAxis.y, zAxis.y, 0),
            SIMD4(xAxis.z, yAxis.z, zAxis.z, 0),
            SIMD4(-simd_dot(xAxis, eye), -simd_dot(yAxis, eye), -simd_dot(zAxis, eye), 1)
        ))
    }

    /// Converts sampled photo points into GPU vertices with organic edge feathering & exact world splat pitch.
    static func makeCluster(
        samples: [JourneyCloudSample],
        aspectRatio: Double,
        clusterIndex: Int,
        maxSide: Int
    ) -> BuiltCluster {
        let aspect = Float(max(0.55, min(1.85, aspectRatio)))
        let hScale: Float = aspect >= 1.0 ? 1.0 / sqrt(aspect) : sqrt(aspect)
        let widthSpan = aspect * hScale
        let heightSpan = hScale
        let pitch = max(widthSpan, heightSpan) / Float(max(24, maxSide))

        var vertices: [UniversePointVertex] = []
        vertices.reserveCapacity(samples.count)

        for (i, sample) in samples.enumerated() {
            let nx = Float(sample.position.x) // -0.5..0.5
            let ny = Float(sample.position.y) // -0.5..0.5
            let lx = nx * widthSpan
            let ly = ny * heightSpan
            let lz = Float(sample.position.z)

            // Soft feathered outer 4% border so the 3D sculpture floats organically without harsh rectangular cutouts
            let edgeX = min(1.0, max(0.0, (0.5 - abs(nx)) / 0.045))
            let edgeY = min(1.0, max(0.0, (0.5 - abs(ny)) / 0.045))
            let edgeAlpha = 0.25 + 0.75 * min(edgeX, edgeY)

            let h1 = fract(sin(Float(i * 127 + clusterIndex * 311) * 0.0173) * 43758.5453)
            let h2 = fract(sin(Float(i * 269 + clusterIndex * 197) * 0.0231) * 28461.1231)
            let h3 = fract(sin(Float(i * 419 + clusterIndex * 521) * 0.0137) * 19283.7412)

            let radialDir = simd_normalize(SIMD3<Float>(
                lx + (h1 - 0.5) * 0.45,
                -ly + (h2 - 0.5) * 0.45,
                lz * 1.45 + (h3 - 0.5) * 0.75
            ) + SIMD3<Float>(0.0001, 0.0001, 0.0001))

            let burst = radialDir * (0.45 + h2 * 1.25)

            vertices.append(UniversePointVertex(
                lx: lx,
                ly: ly,
                lz: lz,
                bx: burst.x,
                by: burst.y,
                bz: burst.z,
                nx: sample.normal.x,
                ny: sample.normal.y,
                nz: sample.normal.z,
                edgeConfidence: sample.edgeConfidence,
                r: Float(sample.rgb.x) / 255.0,
                g: Float(sample.rgb.y) / 255.0,
                b: Float(sample.rgb.z) / 255.0,
                a: 0.98 * edgeAlpha,
                clusterIndex: Float(clusterIndex),
                seed: h1
            ))
        }
        return BuiltCluster(vertices: vertices, worldSplatPitch: pitch)
    }

    /// Minimal, barely-there exhibition-hall atmospheric motes (gives depth cue without turning the scene into outer space).
    static func makeAtmosphericMotes(clusterCount: Int) -> [UniversePointVertex] {
        let count = 150
        let zExtent = Float(max(1, clusterCount)) * 3.1 + 6.0
        var motes: [UniversePointVertex] = []
        motes.reserveCapacity(count)

        for i in 0..<count {
            let f = Float(i)
            let a = fract(sin(f * 12.9898) * 43758.5453)
            let b = fract(sin(f * 78.233) * 24634.6345)
            let c = fract(sin(f * 37.719) * 19532.3917)
            let x = (b - 0.5) * 9.5
            let y = (c - 0.5) * 5.2
            let z = 2.8 - a * zExtent

            motes.append(UniversePointVertex(
                lx: x, ly: y, lz: z,
                bx: 0, by: 0, bz: 0,
                nx: 0, ny: 0, nz: 1,
                edgeConfidence: 1.0,
                r: 0.72, g: 0.80, b: 0.96,
                a: 0.08 + c * 0.11,
                clusterIndex: -1.0,
                seed: c
            ))
        }
        return motes
    }

    private static func fract(_ x: Float) -> Float {
        x - floor(x)
    }
}

// MARK: - Live Spatial Exhibition Controller (MainActor)

@MainActor
final class SpatialUniverseController {
    var clusterCount: Int = 0
    var placements: [SpatialUniverseGeometry.ClusterPlacement] = []

    // Focus & inertial touring camera
    var focusedIndex: Int = 0
    var targetLookAt = SIMD3<Float>(0, 0, 0)
    var currentLookAt = SIMD3<Float>(0, 0, 0)
    var orbitYaw: Float = 0.14
    var targetOrbitYaw: Float = 0.14
    var orbitPitch: Float = 0.04
    var targetOrbitPitch: Float = 0.04
    var orbitDistance: Float = 2.38
    var targetOrbitDistance: Float = 2.38
    var freePanOffset = SIMD3<Float>(0, 0, 0)
    var targetFreePanOffset = SIMD3<Float>(0, 0, 0)

    // Smooth angular coast inertia after releasing drag
    var yawVelocity: Float = 0.0
    var pitchVelocity: Float = 0.0
    var isUserDragging: Bool = false

    // Curved transition flight arc
    var flightArcBoost: Float = 0.0

    // Explosion & peek choreography
    var explosionProgress: Float = 0.0
    var targetExplosionProgress: Float = 1.0
    var shockwaveEnergy: Float = 1.0
    var originalPeekBlend: Float = 0.0
    var targetOriginalPeekBlend: Float = 0.0
    var isAutoTouring: Bool = false
    var reduceMotion: Bool = false

    // Per-cluster state
    var clusterDepthStrength: [Float] = []
    var clusterHighlightPulse: [Float] = []
    var clusterIsAIDepth: [Bool] = []
    var clusterSplatPitch: [Float] = []

    // Geometry storage & batched GPU buffer upload
    private var ambientMotes: [UniversePointVertex] = []
    private var clusterVertices: [Int: [UniversePointVertex]] = [:]
    private(set) var vertexBuffer: MTLBuffer?
    private(set) var vertexCount: Int = 0
    private var device: MTLDevice?

    // Cached view state for screen-space hit-testing
    private var lastViewProjection = matrix_identity_float4x4
    private var elapsed: Float = 0
    private var autoTourTimer: Float = 0

    var onFocusChanged: ((Int) -> Void)?

    var isPerspectiveModified: Bool {
        abs(targetOrbitDistance - 2.38) > 0.18
            || abs(targetOrbitPitch - 0.04) > 0.15
            || simd_length(targetFreePanOffset) > 0.15
    }

    func configure(count: Int, initialIndex: Int, reduceMotion: Bool) {
        let clampedCount = min(SpatialUniverseGeometry.maxClusters, max(0, count))
        self.clusterCount = clampedCount
        self.reduceMotion = reduceMotion
        self.focusedIndex = min(max(0, initialIndex), max(0, clampedCount - 1))
        self.placements = SpatialUniverseGeometry.placements(count: clampedCount, focusedIndex: self.focusedIndex)
        self.clusterDepthStrength = Array(repeating: 0.44, count: clampedCount)
        self.clusterHighlightPulse = Array(repeating: 0.0, count: clampedCount)
        self.clusterIsAIDepth = Array(repeating: false, count: clampedCount)
        self.clusterSplatPitch = Array(repeating: 0.012, count: clampedCount)
        self.ambientMotes = SpatialUniverseGeometry.makeAtmosphericMotes(clusterCount: clampedCount)
        self.clusterVertices.removeAll()
        self.yawVelocity = 0
        self.pitchVelocity = 0
        self.flightArcBoost = 0

        if placements.indices.contains(focusedIndex) {
            let p = placements[focusedIndex]
            targetLookAt = p.universePos
            currentLookAt = reduceMotion ? p.universePos : p.restPos
            targetOrbitYaw = p.yaw + 0.16
            orbitYaw = targetOrbitYaw
        }

        if reduceMotion {
            explosionProgress = 1.0
            targetExplosionProgress = 1.0
            shockwaveEnergy = 0.0
        } else {
            explosionProgress = 0.0
            targetExplosionProgress = 1.0
            shockwaveEnergy = 1.0
        }
        rebuildBuffer()
    }

    func attach(device: MTLDevice) {
        self.device = device
        rebuildBuffer()
    }

    /// Applies one or more built clusters in a single GPU buffer upload to avoid main-thread allocation churn.
    func applyClusters(_ batch: [(index: Int, cluster: SpatialUniverseGeometry.BuiltCluster, isAIDepth: Bool)]) {
        var changed = false
        for item in batch {
            guard item.index >= 0 && item.index < clusterCount else { continue }
            clusterVertices[item.index] = item.cluster.vertices
            clusterSplatPitch[item.index] = item.cluster.worldSplatPitch
            if item.isAIDepth {
                clusterIsAIDepth[item.index] = true
                clusterHighlightPulse[item.index] = 1.0
            }
            changed = true
        }
        if changed {
            rebuildBuffer()
        }
    }

    func triggerExplosion() {
        guard !reduceMotion else {
            explosionProgress = 1.0
            targetExplosionProgress = 1.0
            return
        }
        explosionProgress = 0.0
        targetExplosionProgress = 1.0
        shockwaveEnergy = 1.0
        yawVelocity = 0
        pitchVelocity = 0
        targetFreePanOffset = .zero
        targetOrbitPitch = 0.05
        targetOrbitDistance = 2.48
        if placements.indices.contains(focusedIndex) {
            currentLookAt = placements[focusedIndex].restPos
            targetLookAt = placements[focusedIndex].universePos
            targetOrbitYaw = placements[focusedIndex].yaw + 0.18
        }
    }

    /// Smoothly gathers and converges 3D point-cloud sculptures back into a 2D sheet when returning to gallery.
    func triggerImplosion() {
        guard !reduceMotion else { return }
        isAutoTouring = false
        targetOriginalPeekBlend = 0.0
        targetExplosionProgress = 0.0
        shockwaveEnergy = 0.72
        yawVelocity = 0
        pitchVelocity = 0
        targetFreePanOffset = .zero
        targetOrbitYaw = 0.0
        targetOrbitPitch = 0.0
        if placements.indices.contains(focusedIndex) {
            targetLookAt = placements[focusedIndex].restPos
        }
    }

    func focus(index: Int, notify: Bool = false) {
        guard placements.indices.contains(index) else { return }
        let distanceJumped = abs(index - focusedIndex)
        focusedIndex = index
        targetLookAt = placements[index].universePos
        targetFreePanOffset = .zero
        targetOrbitYaw = placements[index].yaw + (index.isMultiple(of: 2) ? 0.14 : -0.14)
        targetOrbitPitch = 0.04
        targetOrbitDistance = min(max(targetOrbitDistance, 2.05), 2.65)
        yawVelocity = 0
        pitchVelocity = 0
        if !reduceMotion && distanceJumped > 0 {
            flightArcBoost = min(0.55, 0.22 + Float(distanceJumped) * 0.06)
        }
        if notify {
            onFocusChanged?(index)
        }
    }

    func applyDrag(deltaX: Float, deltaY: Float, viewport: CGSize, dt: Float) {
        let scale = max(240.0, Float(min(viewport.width, viewport.height)))
        let dYaw = -deltaX / scale * 2.15
        let dPitch = deltaY / scale * 1.48
        targetOrbitYaw += dYaw
        targetOrbitPitch = max(-0.78, min(0.78, targetOrbitPitch + dPitch))
        targetFreePanOffset.x = max(-0.95, min(0.95, targetFreePanOffset.x - deltaX / scale * 0.22))
        targetFreePanOffset.y = max(-0.65, min(0.65, targetFreePanOffset.y + deltaY / scale * 0.18))

        let safeDt = max(0.008, dt)
        yawVelocity = max(-3.2, min(3.2, yawVelocity * 0.45 + (dYaw / safeDt) * 0.55))
        pitchVelocity = max(-2.2, min(2.2, pitchVelocity * 0.45 + (dPitch / safeDt) * 0.55))
    }

    func applyZoom(factor: Float) {
        targetOrbitDistance = max(0.95, min(7.2, targetOrbitDistance / max(0.2, factor)))
    }

    func applyScrollDelta(_ deltaY: Float) {
        targetOrbitDistance = max(0.95, min(7.2, targetOrbitDistance - deltaY * 0.014))
    }

    func resetView() {
        yawVelocity = 0
        pitchVelocity = 0
        targetFreePanOffset = .zero
        targetOrbitYaw = placements.indices.contains(focusedIndex) ? placements[focusedIndex].yaw + 0.14 : 0.14
        targetOrbitPitch = 0.04
        targetOrbitDistance = 2.38
    }

    /// Screen-space projection hit-test so tapping any floating 3D sculpture flies smoothly right to it.
    func hitTestCluster(at point: CGPoint, in viewport: CGSize) -> Int? {
        guard viewport.width > 1, viewport.height > 1 else { return nil }
        var bestIndex: Int?
        var bestDist: CGFloat = 108

        for idx in 0..<placements.count {
            let world = placements[idx].universePos
            let clip = lastViewProjection * SIMD4<Float>(world.x, world.y, world.z, 1.0)
            guard clip.w > 0.12 else { continue }
            let ndcX = clip.x / clip.w
            let ndcY = clip.y / clip.w
            let sx = CGFloat(ndcX * 0.5 + 0.5) * viewport.width
            let sy = CGFloat(0.5 - ndcY * 0.5) * viewport.height
            let d = hypot(sx - point.x, sy - point.y)
            if d < bestDist {
                bestDist = d
                bestIndex = idx
            }
        }
        return bestIndex
    }

    private func rebuildBuffer() {
        guard let device else { return }
        var all: [UniversePointVertex] = []
        let total = ambientMotes.count + clusterVertices.values.reduce(0) { $0 + $1.count }
        all.reserveCapacity(total)
        all.append(contentsOf: ambientMotes)
        for idx in 0..<clusterCount {
            if let verts = clusterVertices[idx] {
                all.append(contentsOf: verts)
            }
        }
        guard !all.isEmpty else {
            vertexBuffer = nil
            vertexCount = 0
            return
        }
        let byteLength = all.count * MemoryLayout<UniversePointVertex>.stride
        vertexBuffer = device.makeBuffer(bytes: all, length: byteLength, options: .storageModeShared)
        vertexCount = all.count
    }

    func stepAndMakeUniforms(
        dt: Float,
        viewportSize: CGSize,
        drawableScale: Float
    ) -> (UniverseUniforms, [ClusterUniform]) {
        elapsed += dt

        // 1. Animate 2D <-> 3D spatial burst / implosion
        let isImploding = targetExplosionProgress < explosionProgress
        let expRate: Float = reduceMotion ? 1.0 : min(1.0, dt * (isImploding ? 5.4 : 2.35))
        explosionProgress += (targetExplosionProgress - explosionProgress) * expRate
        if abs(targetExplosionProgress - explosionProgress) < 0.002 {
            explosionProgress = targetExplosionProgress
        }
        shockwaveEnergy = max(0.0, shockwaveEnergy - dt * 0.78)

        // 2. Smooth original-photo peek blend
        originalPeekBlend += (targetOriginalPeekBlend - originalPeekBlend) * min(1.0, dt * 9.5)

        // 3. Inertial angular coast after drag release (oil-ui 流淌 feel)
        if !isUserDragging && !reduceMotion {
            targetOrbitYaw += yawVelocity * dt
            targetOrbitPitch = max(-0.78, min(0.78, targetOrbitPitch + pitchVelocity * dt))
            let coastDecay = pow(0.06, dt)
            yawVelocity *= coastDecay
            pitchVelocity *= coastDecay
            if abs(yawVelocity) < 0.002 { yawVelocity = 0 }
            if abs(pitchVelocity) < 0.002 { pitchVelocity = 0 }
        }

        // 4. Optional calm Auto-Tour gliding smoothly along the 3D exhibition ribbon
        if isAutoTouring && !reduceMotion && clusterCount > 1 && targetOriginalPeekBlend < 0.1 {
            targetOrbitYaw += dt * 0.12
            autoTourTimer += dt
            if autoTourTimer >= 5.5 {
                autoTourTimer = 0
                let next = (focusedIndex + 1) % clusterCount
                focus(index: next, notify: true)
            }
        } else {
            autoTourTimer = 0
        }

        // 5. Critically-damped camera interpolation + curved flight arc breathing
        flightArcBoost *= pow(0.03, dt)
        let camLerp = reduceMotion ? Float(1.0) : min(1.0, dt * 5.6)
        currentLookAt += (targetLookAt - currentLookAt) * camLerp
        freePanOffset += (targetFreePanOffset - freePanOffset) * camLerp
        orbitYaw += (targetOrbitYaw - orbitYaw) * camLerp
        orbitPitch += (targetOrbitPitch - orbitPitch) * camLerp
        orbitDistance += (targetOrbitDistance - orbitDistance) * camLerp

        // Subtle automatic Lissajous micro-parallax sway so 3D depth relief is IMMEDIATELY legible at rest
        let idleSwayStrength: Float = (reduceMotion || isUserDragging || targetOriginalPeekBlend > 0.1) ? 0.0 : 1.0
        let swayYaw = sin(elapsed * 0.58) * 0.145 * idleSwayStrength * explosionProgress
        let swayPitch = cos(elapsed * 0.44) * 0.045 * idleSwayStrength * explosionProgress

        let effectiveYaw = orbitYaw + swayYaw
        let effectivePitch = max(-0.82, min(0.82, orbitPitch + swayPitch))
        let effectiveDist = orbitDistance + flightArcBoost * 0.72

        let lookTarget = currentLookAt + freePanOffset + SIMD3<Float>(0, flightArcBoost * 0.18, 0)
        let cosPitch = cos(effectivePitch)
        let eyeOffset = SIMD3<Float>(
            sin(effectiveYaw) * cosPitch * effectiveDist,
            sin(effectivePitch) * effectiveDist,
            cos(effectiveYaw) * cosPitch * effectiveDist
        )
        let eye = lookTarget + eyeOffset

        let fovY: Float = 48.0 * .pi / 180.0
        let aspect = Float(max(1, viewportSize.width) / max(1, viewportSize.height))
        let proj = SpatialUniverseGeometry.perspectiveMatrix(
            fovYRadians: fovY,
            aspect: aspect,
            nearZ: 0.08,
            farZ: 140.0
        )
        let view = SpatialUniverseGeometry.lookAt(eye: eye, target: lookTarget, up: SIMD3(0, 1, 0))
        let vp = proj * view
        lastViewProjection = vp

        // Exact perspective focal length in physical drawable pixels for adaptive splat sizing
        let drawableHeight = Float(max(1, viewportSize.height)) * max(1.0, drawableScale)
        let focalPixels = drawableHeight / (2.0 * tan(fovY * 0.5))

        // 6. Build per-cluster uniforms
        var clusterUniforms: [ClusterUniform] = []
        clusterUniforms.reserveCapacity(max(1, clusterCount))

        for idx in 0..<clusterCount {
            let p = placements[idx]
            let isFocused = idx == focusedIndex
            let targetDepth: Float = clusterIsAIDepth[idx] ? (isFocused ? 0.80 : 0.62) : (isFocused ? 0.46 : 0.34)
            clusterDepthStrength[idx] += (targetDepth - clusterDepthStrength[idx]) * min(1.0, dt * 4.2)
            clusterHighlightPulse[idx] = max(0.0, clusterHighlightPulse[idx] - dt * 1.5)

            let distIndex = abs(idx - focusedIndex)
            let focusWeight: Float = isFocused ? 1.0 : max(0.0, 1.0 - Float(distIndex) * 0.32)

            clusterUniforms.append(ClusterUniform(
                restPosScale: SIMD4(p.restPos.x, p.restPos.y, p.restPos.z, p.restScale),
                universePosScale: SIMD4(p.universePos.x, p.universePos.y, p.universePos.z, p.universeScale),
                orientationParams: SIMD4(p.yaw, p.pitch, clusterDepthStrength[idx], focusWeight),
                visualParams: SIMD4(1.0, clusterHighlightPulse[idx], clusterIsAIDepth[idx] ? 1.0 : 0.0, clusterSplatPitch[idx])
            ))
        }
        if clusterUniforms.isEmpty {
            clusterUniforms.append(ClusterUniform(
                restPosScale: .zero,
                universePosScale: .zero,
                orientationParams: .zero,
                visualParams: SIMD4(1, 0, 0, 0.012)
            ))
        }

        let uniforms = UniverseUniforms(
            viewProjection: vp,
            cameraPosTime: SIMD4(eye.x, eye.y, eye.z, elapsed),
            explosionParams: SIMD4(explosionProgress, shockwaveEnergy, focalPixels, effectiveDist),
            styleParams: SIMD4(originalPeekBlend, reduceMotion ? 1.0 : 0.0, Float(clusterCount), max(1.0, drawableScale))
        )

        return (uniforms, clusterUniforms)
    }
}

// MARK: - MTKView Metal Renderer

@MainActor
final class SpatialUniverseMetalCoordinator: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let controller: SpatialUniverseController
    private var lastDrawTime: CFTimeInterval = CACurrentMediaTime()

    init?(device: MTLDevice, view: MTKView, controller: SpatialUniverseController) {
        self.device = device
        self.controller = controller
        guard let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vertexFn = library.makeFunction(name: "universePointVertex"),
              let fragmentFn = library.makeFunction(name: "universePointFragment") else {
            return nil
        }

        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
        desc.depthAttachmentPixelFormat = view.depthStencilPixelFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha

        let depthDesc = MTLDepthStencilDescriptor()
        depthDesc.depthCompareFunction = .lessEqual
        depthDesc.isDepthWriteEnabled = true

        guard let pipeline = try? device.makeRenderPipelineState(descriptor: desc),
              let depthStencil = device.makeDepthStencilState(descriptor: depthDesc) else {
            return nil
        }

        self.commandQueue = queue
        self.pipelineState = pipeline
        self.depthState = depthStencil
        super.init()

        controller.attach(device: device)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let drawable = view.currentDrawable,
              let passDesc = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDesc) else {
            return
        }

        let now = CACurrentMediaTime()
        let dt = Float(min(0.05, max(0.001, now - lastDrawTime)))
        lastDrawTime = now

        let boundsSize = view.bounds.size
        let dpr = boundsSize.height > 1 ? Float(view.drawableSize.height / boundsSize.height) : 2.0
        var (uniforms, clusters) = controller.stepAndMakeUniforms(
            dt: dt,
            viewportSize: boundsSize,
            drawableScale: dpr
        )

        if let buffer = controller.vertexBuffer, controller.vertexCount > 0 {
            encoder.setRenderPipelineState(pipelineState)
            encoder.setDepthStencilState(depthState)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<UniverseUniforms>.stride, index: 1)
            clusters.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    encoder.setVertexBytes(base, length: raw.count, index: 2)
                }
            }
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: controller.vertexCount)
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }
}

// MARK: - SwiftUI Cross-Platform Metal Stage View

#if os(macOS)
struct SpatialUniverseMetalStage: NSViewRepresentable {
    let controller: SpatialUniverseController

    func makeCoordinator() -> CoordinatorBox { CoordinatorBox() }

    func makeNSView(context: Context) -> UniverseInteractiveMTKView {
        let view = UniverseInteractiveMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.controller = controller
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.depthStencilPixelFormat = .depth32Float
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.layer?.isOpaque = false

        if let device = view.device,
           let renderer = SpatialUniverseMetalCoordinator(device: device, view: view, controller: controller) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateNSView(_ nsView: UniverseInteractiveMTKView, context: Context) {
        nsView.controller = controller
    }

    final class CoordinatorBox {
        var renderer: SpatialUniverseMetalCoordinator?
    }

    final class UniverseInteractiveMTKView: MTKView {
        weak var controller: SpatialUniverseController?

        override func scrollWheel(with event: NSEvent) {
            let delta = Float(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.28 : event.scrollingDeltaY * 2.5)
            controller?.applyScrollDelta(delta)
        }
    }
}
#elseif os(iOS)
struct SpatialUniverseMetalStage: UIViewRepresentable {
    let controller: SpatialUniverseController

    func makeCoordinator() -> CoordinatorBox { CoordinatorBox() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.depthStencilPixelFormat = .depth32Float
        view.colorPixelFormat = .bgra8Unorm
        view.preferredFramesPerSecond = 120
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.isOpaque = false
        view.backgroundColor = .clear

        if let device = view.device,
           let renderer = SpatialUniverseMetalCoordinator(device: device, view: view, controller: controller) {
            context.coordinator.renderer = renderer
            view.delegate = renderer
        }
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    final class CoordinatorBox {
        var renderer: SpatialUniverseMetalCoordinator?
    }
}
#else
struct SpatialUniverseMetalStage: View {
    let controller: SpatialUniverseController

    var body: some View {
        Color.clear
    }
}
#endif
