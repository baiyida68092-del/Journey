#if os(macOS)
import AppKit
import MetalKit
import Observation
import SwiftUI
import simd

/// AppKit supplies input in points. The same normalized photo coordinates drive the
/// camera, hit-testing and movie, including across a Retina display change.
@MainActor @Observable
final class PassagePlayer: NSObject, MTKViewDelegate {
    private(set) var artwork: PassageArtwork?
    private(set) var level = PassagePose.cloud
    private(set) var playing = false
    private(set) var previewing = false
    private(set) var indicatedLevel: Float = 0
    private(set) var error: String?
    private(set) var flatDepth = false
    private(set) var refining = false
    var isInside: Bool { level > 0.72 }
    var reduced = false

    @ObservationIgnored private(set) var anchor = SIMD2<Float>(repeating: 0.5)
    @ObservationIgnored private(set) var orbit = SIMD2<Float>.zero
    @ObservationIgnored private var pose = PassagePose()
    @ObservationIgnored private var frame: PassageFrame?
    @ObservationIgnored private var frameRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    @ObservationIgnored private var cursor: SIMD2<Float>?
    @ObservationIgnored private var lastDraw: CFTimeInterval = 0
    @ObservationIgnored private var previousLevel = PassagePose.cloud
    @ObservationIgnored private var clock: Float = 0
    @ObservationIgnored private var travelStart: Float = 0
    @ObservationIgnored private var travelDuration: Float = 0
    @ObservationIgnored private var travelElapsed: Float = 0
    @ObservationIgnored private var visibility = true
    @ObservationIgnored weak var canvas: MTKView?

    func load(photo: JourneyPhoto, source: JourneyImageSource?, recipe: PhotoRecipe,
              entryAnchor: SIMD2<Float>? = nil) async {
        let first = artwork == nil
        indicatedLevel = 0
        error = nil
        playing = false
        previewing = false
        artwork = nil
        frame = nil
        flatDepth = false
        canvas?.isPaused = true
        refining = false
        let landing = first && entryAnchor != nil && !reduced
        let target = first ? PassagePose.cloud : level
        anchor = first ? (entryAnchor ?? SIMD2(repeating: 0.5)) : SIMD2(repeating: 0.5)
        orbit = .zero
        do {
            guard let source else { throw PassageFailure.photo }
            // The gallery already rendered this size. Let its grains keep moving
            // while the full resolution and depth model become available.
            if landing, let thumbnail = await PhotoProcessor.shared.render(
                source: source, recipe: recipe, limit: 640, allowHDR: false, allowNetwork: false
            ), let draft = try? await PassageArtwork.make(image: thumbnail, depth: nil) {
                try Task.checkCancellation()
                refining = true
                artwork = draft
                lastDraw = 0
                pose = PassagePose(travel: target * 0.79, anchor: anchor, arrival: 1)
                go(target, duration: 0.78)
            }
            let value = try await PassageArtwork.load(photo: photo, source: source, recipe: recipe)
            try Task.checkCancellation()
            flatDepth = !value.scene.hasDepth
            artwork = value
            if refining {
                refining = false
                pose.depthBlend = reduced ? 1 : 0
                wake()
            } else {
                pose = PassagePose(travel: reduced ? target : 0, anchor: anchor, reduced: reduced)
                lastDraw = 0
                go(target, duration: first ? 1.65 : (target > 0.7 ? 1.4 : 0.68))
            }
        } catch {
            guard !Task.isCancelled else { return }
            refining = false
            artwork = nil
            canvas?.isPaused = true
            self.error = error.localizedDescription
        }
    }

    func setVisible(_ active: Bool) {
        visibility = active
        lastDraw = 0
        canvas?.isPaused = !active || artwork == nil
    }

    func setMotion(_ reduce: Bool) {
        reduced = reduce
        pose.reduced = reduce
        if reduce {
            playing = false
            pose.touch = 0
            pose.arrival = 0
            pose.depthBlend = 1
            go(level, duration: 0)
        }
        wake()
    }

    private func wake() {
        guard let canvas, visibility, artwork != nil else { return }
        if canvas.isPaused { lastDraw = 0 }
        canvas.preferredFramesPerSecond = 60
        canvas.isPaused = false
    }

    func go(_ value: Float, duration: Float = 0.85) {
        playing = false
        previewing = false
        level = min(1, max(0, value))
        travelStart = pose.travel
        travelDuration = reduced ? 0 : duration
        travelElapsed = 0
        if travelDuration == 0 { pose.travel = level }
        wake()
    }

    func toggleOriginal() {
        if level < 0.012 {
            go(previousLevel)
        } else {
            previousLevel = level
            go(0)
        }
    }

    func reset() {
        anchor = SIMD2(repeating: 0.5)
        orbit = .zero
        go(PassagePose.cloud)
    }

    func toggleFilm() {
        if !previewing { clock = 0 }
        previewing = true
        playing.toggle()
        wake()
    }

    func advance(_ delta: Float) {
        go((previewing ? pose.travel : level) + delta, duration: 0.12)
    }

    func choose(_ point: SIMD2<Float>) {
        let local = (point - SIMD2<Float>(Float(frameRect.minX), Float(frameRect.minY)))
            / SIMD2<Float>(Float(frameRect.width), Float(frameRect.height))
        guard let scene = artwork?.scene, let frame,
              let uv = scene.pick(local, frame: frame) else {
            if isInside { go(PassagePose.cloud) }
            return
        }
        anchor = uv
        orbit = .zero
        go(1, duration: isInside ? 0.55 : 1.48)
    }

    func pan(_ delta: SIMD2<Float>) {
        if previewing { go(pose.travel, duration: 0) }
        if level < 0.02 { go(PassagePose.cloud, duration: 0.45) }
        orbit = simd_clamp(orbit + delta * SIMD2(-2.45, 2.2), SIMD2(repeating: -1), SIMD2(repeating: 1))
        wake()
    }

    func hover(_ point: SIMD2<Float>?) {
        cursor = point
        if !reduced, level > 0.01, !previewing { wake() }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { wake() }

    private func tick(_ dt: Float) -> PassagePose {
        if previewing {
            if playing { clock += dt }
            let u = min(1, clock / Float(PassageMovie.seconds))
            pose = PassagePose.film(at: u, anchor: anchor, orbit: orbit)
            if u >= 1 { go(level, duration: 0.82) }
            return pose
        }
        pose.time += dt
        pose.arrival = max(0, pose.arrival - dt / 0.78)
        pose.depthBlend = min(1, pose.depthBlend + dt / 0.48)
        travelElapsed += dt
        let progress = travelDuration > 0 ? min(1, travelElapsed / travelDuration) : 1
        // Linear scrubbing with a short catch-up for wheel events, eased travel for taps.
        let u = travelDuration < 0.2 ? progress : PassagePose.ease(0, 1, progress)
        pose.travel = travelStart + (level - travelStart) * u
        let response: Float = reduced ? 1 : 1 - exp(-dt * 9)
        pose.anchor += (anchor - pose.anchor) * response
        pose.orbit += (orbit - pose.orbit) * response
        pose.touch += ((cursor != nil && !reduced ? 1 : 0) - pose.touch) * response
        if let cursor {
            if pose.pointer.x < 0 || pose.touch < 0.08 { pose.pointer = cursor }
            pose.pointer += (cursor - pose.pointer) * (1 - exp(-dt * 22))
        }
        var live = pose
        if !reduced {
            if pose.pointer.x >= 0 {
                live.orbit += (pose.pointer - 0.5) * SIMD2<Float>(0.22, -0.18) * pose.touch
            }
            let drift = sin(pose.time * 0.52) * 0.055
            live.orbit.x += drift * (1 - PassagePose.ease(0.48, 0.94, live.travel))
        }
        return live
    }

    func draw(in view: MTKView) {
        guard visibility, let artwork, let window = view.window, window.occlusionState.contains(.visible),
              view.drawableSize.width > 1, view.drawableSize.height > 1,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        let now = CACurrentMediaTime()
        let dt = Float(lastDraw > 0 ? min(0.08, now - lastDraw) : 1 / 60)
        lastDraw = now
        let live = tick(dt)
        if indicatedLevel != live.travel { indicatedLevel = live.travel }
        let drawableSize = view.drawableSize
        var size = drawableSize
        var viewport: MTLViewport?
        if previewing {
            let movie = PassageMovie.size(for: artwork.scene.aspect)
            let scale = min(drawableSize.width / movie.width, drawableSize.height / movie.height)
            size = CGSize(width: movie.width * scale, height: movie.height * scale)
            viewport = MTLViewport(originX: (drawableSize.width - size.width) * 0.5,
                                   originY: (drawableSize.height - size.height) * 0.5,
                                   width: size.width, height: size.height, znear: 0, zfar: 1)
        }
        let x = size.width / drawableSize.width, y = size.height / drawableSize.height
        frameRect = CGRect(x: (1 - x) / 2, y: (1 - y) / 2, width: x, height: y)
        let next = PassageFrame(pose: live, photoAspect: artwork.scene.aspect,
                                size: size, hasDepth: artwork.scene.hasDepth, presentation: !previewing)
        guard let command = artwork.renderer.encode(scene: artwork.scene, frame: next, pass: pass,
                                                     viewport: viewport) else { return }
        frame = next
        command.present(drawable)
        command.commit()
        let settled = !playing && pose.depthBlend >= 1 && travelElapsed >= travelDuration && simd_distance(orbit, pose.orbit) < 0.0005
            && simd_distance(anchor, pose.anchor) < 0.0005 && (pose.touch < 0.002 || pose.touch > 0.998)
        let stationary = cursor.map { simd_distance($0, pose.pointer) < 0.001 } ?? true
        if (previewing && !playing) || (settled && (reduced || level < 0.001 || (level > 0.995 && stationary))) {
            view.isPaused = true
        } else {
            let fps = settled ? 30 : 60
            if view.preferredFramesPerSecond != fps { view.preferredFramesPerSecond = fps }
        }
    }
}

struct PassageCanvas: NSViewRepresentable {
    let player: PassagePlayer
    let active: Bool

    func makeNSView(context: Context) -> PassageMetalView {
        let view = PassageMetalView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.depthStencilPixelFormat = .depth32Float
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0.024, 0.026, 0.034, 1)
        view.preferredFramesPerSecond = 60
        view.isPaused = true
        view.active = active
        view.player = player
        view.delegate = player
        player.canvas = view
        player.setVisible(active)
        return view
    }
    func updateNSView(_ view: PassageMetalView, context: Context) {
        if view.active != active {
            view.active = active
            player.setVisible(active)
        }
    }
    static func dismantleNSView(_ view: PassageMetalView, coordinator: ()) {
        view.isPaused = true
        view.delegate = nil
        view.player = nil
    }
}

final class PassageMetalView: MTKView {
    weak var player: PassagePlayer?
    var active = true
    private var tracking: NSTrackingArea?
    private var down: CGPoint?
    private var previous: CGPoint?
    private var dragged = false

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited,
                                                          .inVisibleRect], owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }

    private func local(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
    }
    private func normalized(_ p: CGPoint) -> SIMD2<Float> {
        SIMD2(Float(p.x / max(1, bounds.width)), Float(p.y / max(1, bounds.height)))
    }
    override func mouseMoved(with event: NSEvent) { player?.hover(normalized(local(event))) }
    override func mouseExited(with event: NSEvent) { player?.hover(nil) }
    override func mouseDown(with event: NSEvent) {
        down = local(event)
        previous = down
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        let p = local(event)
        guard let down, let previous, dragged || hypot(p.x - down.x, p.y - down.y) > 3 else { return }
        dragged = true
        player?.hover(nil)
        player?.pan(normalized(p) - normalized(previous))
        self.previous = p
    }
    override func mouseUp(with event: NSEvent) {
        if !dragged, down != nil { player?.choose(normalized(local(event))) }
        down = nil
        previous = nil
    }
    override func scrollWheel(with event: NSEvent) {
        let factor: CGFloat = event.hasPreciseScrollingDeltas ? 0.00155 : 0.052
        player?.advance(Float(event.scrollingDeltaY * factor))
    }
    override func magnify(with event: NSEvent) { player?.advance(Float(event.magnification) * 1.15) }
}
#endif
