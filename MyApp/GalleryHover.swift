#if os(macOS)
import AppKit
import MetalKit
import SwiftUI
import simd

/// Coordinates here are in gallery points, measured down from the top left.
struct GalleryHoverTarget {
    let tileID: String
    let photoID: String
    let rect: CGRect
    let radius: CGFloat
    let image: CGImage

    var imageRect: CGRect {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    func photoPoint(_ point: CGPoint) -> SIMD2<Float> {
        let image = imageRect
        return SIMD2(Float((point.x - image.minX) / image.width), Float((point.y - image.minY) / image.height))
    }
}

/// A moving cursor leaves short-lived grains. Only a deliberate rest can turn into a visit.
/// Times are measured by the display clock, independently of frame rate and mouse polling.
struct GalleryDwell {
    static let duration = 2.5
    static let burstDuration = 0.48
    static let trailLife = 0.36
    static let tolerance: CGFloat = 22
    private(set) var tileID: String?
    private(set) var point = CGPoint.zero
    private(set) var trail: [SIMD4<Float>] = []
    private var origin = CGPoint.zero
    private var since: Double = 0
    private var released: Double?
    private var burstStart: Double?

    var bursting: Bool { burstStart != nil }
    var tracking: Bool { tileID != nil && released == nil }

    mutating func move(_ p: CGPoint, over tile: String, at now: Double) {
        guard !bursting else { return }
        let newVisit = !tracking || tileID != tile
        // A trace samples one thumbnail. Never recolour old sparks with the next one.
        if tileID != tile { trail.removeAll(keepingCapacity: true) }
        if newVisit || hypot(p.x - origin.x, p.y - origin.y) > Self.tolerance {
            origin = p
            since = now
        }
        if newVisit || hypot(p.x - point.x, p.y - point.y) >= 2 {
            if trail.count == 18 { trail.removeFirst() }
            trail.append(SIMD4(Float(p.x), Float(p.y), Float(now), Float(now * 17).truncatingRemainder(dividingBy: 1)))
        }
        point = p
        tileID = tile
        released = nil
    }

    mutating func leave(at now: Double) {
        guard tracking, !bursting else { return }
        released = now
    }

    struct Frame {
        var charge: Float
        var burst: Float
        var opacity: Float
        var hold: Bool
        var enter: Bool
    }

    mutating func advance(to now: Double) -> Frame? {
        guard tileID != nil else { return nil }
        trail.removeAll { Float(now) - $0.z >= Float(Self.trailLife) }
        let age = max(0, (released ?? now) - since)
        let fade = max(0, 1 - (now - (released ?? now)) / Self.trailLife)
        guard fade > 0 else { self = Self(); return nil }
        if tracking, age >= Self.duration, !bursting { burstStart = now }
        let burst = min(1, max(0, (now - (burstStart ?? now)) / Self.burstDuration))
        let frame = Frame(charge: Float(min(1, max(0, (age - 0.15) / (Self.duration - 0.15)))),
                          burst: Float(burst), opacity: Float(fade),
                          hold: tracking && age >= 0.15, enter: burst >= 1)
        if frame.enter { self = Self() }
        return frame
    }
}

/// Published by loaded grid cells only. The flow already knows its visible tile rectangles.
struct GalleryGridFrames: PreferenceKey {
    struct Cell {
        let id: String
        let bounds: Anchor<CGRect>
        let image: CGImage
    }
    static var defaultValue: [Cell] { [] }
    static func reduce(value: inout [Cell], nextValue: () -> [Cell]) { value += nextValue() }
}

/// One input surface for the viewport, never one timer, GPU layer or event monitor per photo.
struct GalleryPointerOverlay: NSViewRepresentable {
    let hasDayBar: Bool
    let revision: Int
    let day: String?
    let resolve: (CGPoint) -> GalleryHoverTarget?
    let hold: (Bool) -> Void
    let enter: (String, SIMD2<Float>) -> Void
    var scroll: ((CGFloat) -> Void)? = nil

    func makeNSView(context: Context) -> GalleryPointerView { GalleryPointerView(input: self) }
    func updateNSView(_ view: GalleryPointerView, context: Context) {
        if view.input.day != day || view.input.revision != revision { view.stop() }
        view.input = self
    }
    static func dismantleNSView(_ view: GalleryPointerView, coordinator: ()) { view.detach() }
}

final class GalleryPointerView: NSView, MTKViewDelegate {
    var input: GalleryPointerOverlay
    private var tracking: NSTrackingArea?
    private var monitor: Any?
    private weak var enabledMovesIn: NSWindow?
    private var lastPointer: CGPoint?
    private var surface: MTKView?
    private var target: GalleryHoverTarget?
    private var texture: MTLTexture?
    private var dwell = GalleryDwell()
    private var holding = false
    private let start = CACurrentMediaTime()
    private var now: Double { CACurrentMediaTime() - start }
    private var ignoreUntil: Double = 0
    private var flow: Bool { input.scroll != nil }

    init(input: GalleryPointerOverlay) {
        self.input = input
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited,
                                                        .inVisibleRect], owner: self, userInfo: nil)
        tracking = area
        addTrackingArea(area)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        detach()
        guard let window else { return }
        updateTrackingAreas()
        lastPointer = window.mouseLocationOutsideOfEventStream
        if !window.acceptsMouseMovedEvents {
            window.acceptsMouseMovedEvents = true
            enabledMovesIn = window
        }
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
                                                name: NSWindow.didResignKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
                                                name: NSWindow.willStartLiveResizeNotification, object: window)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel, .leftMouseDown, .rightMouseDown,
                                                              .otherMouseDown, .keyDown, .magnify]) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            if event.type == .mouseMoved {
                if window.isKeyWindow, self.lastPointer != event.locationInWindow {
                    self.lastPointer = event.locationInWindow
                    self.mouseMoved(with: event)
                }
                return event
            }
            let escape = event.type == .keyDown && event.keyCode == 53 && self.dwell.tracking
            self.interrupted()
            if escape { return nil }
            if event.type == .scrollWheel, let scroll = self.input.scroll,
               self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                scroll(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12))
                return nil
            }
            return event
        }
    }

    @objc private func interrupted() {
        ignoreUntil = now + 0.16
        stop()
    }

    func detach() {
        stop()
        enabledMovesIn?.acceptsMouseMovedEvents = false
        enabledMovesIn = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSWindow.willStartLiveResizeNotification, object: nil)
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
    }

    private func setHold(_ value: Bool) {
        if value != holding { holding = value; input.hold(value) }
    }

    func stop() {
        guard target != nil || holding else { return }
        setHold(false)
        dwell = GalleryDwell()
        target = nil
        texture = nil
        surface?.isPaused = true
        surface?.isHidden = true
    }

    private func isPhotoArea(_ p: CGPoint) -> Bool {
        guard bounds.contains(p), visibleRect.contains(p), let window,
              !inLiveResize, window.attachedSheet == nil else { return false }
        let top = max(0, convert(window.contentLayoutRect, from: nil).minY)
        if p.y < top + (input.hasDayBar ? 56 : 0) { return false }
        if flow && abs(p.x - bounds.midX) < 110 && p.y > bounds.maxY - 76 { return false }
        return true
    }

    // Deliberately ignore mouseEntered. A still cursor after Back or a window switch
    // must not initiate a new visit, even when the photos scroll under it.
    override func mouseMoved(with event: NSEvent) {
        guard !dwell.bursting, now >= ignoreUntil, NSEvent.pressedMouseButtons == 0 else { return }
        let p = convert(event.locationInWindow, from: nil)
        guard isPhotoArea(p), let hit = input.resolve(p) else { leave(); return }
        if target?.tileID != hit.tileID || target?.image !== hit.image {
            guard let renderer = GalleryGrainRenderer.shared,
                  let pixels = renderer.texture(for: hit.image) else { stop(); return }
            texture = pixels
            if surface == nil {
                let view = MTKView(frame: bounds, device: renderer.device)
                view.autoresizingMask = [.width, .height]
                view.colorPixelFormat = .bgra8Unorm
                view.clearColor = MTLClearColorMake(0, 0, 0, 0)
                view.layer?.isOpaque = false
                view.isPaused = true
                view.preferredFramesPerSecond = 60
                view.delegate = self
                addSubview(view)
                surface = view
            }
        }
        target = hit
        dwell.move(p, over: hit.tileID, at: now)
        if let surface, surface.isPaused {
            surface.isHidden = false
            surface.isPaused = false
        }
    }

    override func mouseExited(with event: NSEvent) { leave() }

    private func leave() {
        guard !dwell.bursting else { return }
        dwell.leave(at: now)
        setHold(false)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if dwell.tracking && inLiveResize { stop() }
    }

    func draw(in view: MTKView) {
        guard let window, window.isKeyWindow, window.occlusionState.contains(.visible),
              let texture, let renderer = GalleryGrainRenderer.shared, var hit = target else { stop(); return }
        let time = now
        let point = dwell.point
        if dwell.tracking && !dwell.bursting {
            if isPhotoArea(point), let current = input.resolve(point), current.tileID == hit.tileID,
               current.photoID == hit.photoID, current.image === hit.image {
                hit = current
                target = current
            } else {
                leave()
            }
        }
        let wasBursting = dwell.bursting
        guard let frame = dwell.advance(to: time) else { stop(); return }
        if !wasBursting && dwell.bursting {
            Task.detached(priority: .userInitiated) { _ = PassageRenderer.shared }
        }
        if frame.enter {
            view.isPaused = true
            setHold(false)
            input.enter(hit.photoID, hit.photoPoint(point))
            return
        }
        setHold(frame.hold)
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let command = renderer.encode(target: hit, texture: texture, point: point, frame: frame,
                                            trail: dwell.trail, time: time, size: bounds.size,
                                            scale: view.drawableSize.width / max(1, bounds.width), pass: pass) else {
            stop()
            return
        }
        command.present(drawable)
        command.commit()
    }
}
#endif
