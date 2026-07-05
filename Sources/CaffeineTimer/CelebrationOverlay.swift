import AppKit
import CoreGraphics

/// The optional "timer ended" animation, chosen in Settings (default: none).
enum CelebrationStyle: String, CaseIterable {
    case none, ripple, edgeGlow, confetti, steam

    /// Label for the Settings picker.
    var label: String {
        switch self {
        case .none:     return "None"
        case .ripple:   return "Ripple from the cup"
        case .edgeGlow: return "Screen-edge glow"
        case .confetti: return "Confetti"
        case .steam:    return "Coffee steam"
        }
    }
}

/// Plays a brief full-screen celebration when a timed session expires naturally.
///
/// Deliberately the opposite of `DurationDragOverlay` in window behavior: borderless,
/// transparent, `ignoresMouseEvents`, never key/activating — it must not steal focus or
/// intercept a single click. It also must never light up a dark machine: `play` skips
/// entirely when the screen is locked, and skips any display that is asleep (the
/// notification still fires; it lands silently in Notification Center).
final class CelebrationOverlay {

    /// Overlays retain themselves here while animating (nothing else owns them).
    private static var active: [CelebrationOverlay] = []

    private let window: NSWindow
    private let view: CelebrationView
    private var frameTimer: Timer?

    /// Play `style` on the appropriate screens. `anchor` is the menu-bar cup position in
    /// screen coordinates (bottom-center of the status item); falls back to top-center.
    static func play(style: CelebrationStyle, anchor: CGPoint?) {
        guard style != .none, !isScreenLocked() else { return }
        // Replace any in-flight celebration (e.g. rapid Preview clicks) instead of stacking
        // windows and 60fps timers — there is only ever one celebration playing.
        active.forEach { $0.finish() }
        // Anchored styles play once, on the screen holding the cup; ambient styles play
        // on every awake display.
        let screens: [NSScreen]
        switch style {
        case .ripple, .steam:
            let host = anchor.flatMap { p in NSScreen.screens.first { NSPointInRect(p, $0.frame) } }
            screens = [host ?? NSScreen.main].compactMap { $0 }
        case .confetti, .edgeGlow:
            screens = NSScreen.screens
        case .none:
            return
        }
        for screen in screens where !isDisplayAsleep(screen) {
            active.append(CelebrationOverlay(style: style, screen: screen, anchor: anchor))
        }
    }

    // MARK: Guards

    /// True when the login/lock screen is up — celebrating over it would be wrong even
    /// though the display is technically awake.
    private static func isScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }

    /// True when `screen`'s display is asleep — drawing there could force it awake.
    private static func isDisplayAsleep(_ screen: NSScreen) -> Bool {
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        else { return false }
        return CGDisplayIsAsleep(id) != 0
    }

    // MARK: Lifecycle

    private init(style: CelebrationStyle, screen: NSScreen, anchor: CGPoint?) {
        view = CelebrationView(style: style, screenFrame: screen.frame, anchorScreen: anchor)
        window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true            // pure chrome: every click passes through
        window.level = .statusBar                   // above normal windows, below screen saver
        // No .fullScreenAuxiliary: this fires asynchronously (timer expiry), so it must NOT
        // barge into another app's fullscreen Space (video, Keynote, a game). The cost is that
        // it also won't show while the user is in a fullscreen Space — the polite tradeoff.
        window.collectionBehavior = [.canJoinAllSpaces, .transient]
        window.contentView = view
        window.orderFrontRegardless()               // shown without ever becoming key

        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func tick() {
        if view.advance() {
            // Full-view redraw at 60fps is deliberate: the animation lasts ≤2.8s, and per-style
            // dirty-rect tracking risks visual clipping for a negligible, transient CPU win.
            view.needsDisplay = true
        } else {
            finish()
        }
    }

    private func finish() {
        frameTimer?.invalidate()
        frameTimer = nil
        window.orderOut(nil)
        Self.active.removeAll { $0 === self }
    }

    deinit { frameTimer?.invalidate() }
}

/// Draws one celebration style, driven by `advance()` at ~60fps until its duration elapses.
private final class CelebrationView: NSView {
    private let style: CelebrationStyle
    private let anchor: CGPoint                     // in view coordinates
    private let start = CACurrentMediaTime()
    private let duration: TimeInterval
    private var particles: [Particle] = []
    private let cupImage: NSImage? // loaded once; drawSteam runs at 60fps

    /// One confetti piece: launched from the anchor, pulled down by gravity, spinning.
    private struct Particle {
        var origin: CGPoint
        var velocity: CGVector
        var color: NSColor
        var size: CGFloat
        var spin: CGFloat          // radians/sec
        var isRound: Bool
    }

    init(style: CelebrationStyle, screenFrame: NSRect, anchorScreen: CGPoint?) {
        self.style = style
        switch style {
        case .confetti:  duration = 2.8
        case .steam:     duration = 2.6
        case .ripple:    duration = 2.4
        default:         duration = 2.2
        }
        // Screen → view coordinates (view fills the screen's frame).
        let a = anchorScreen.map { CGPoint(x: $0.x - screenFrame.minX, y: $0.y - screenFrame.minY) }
        let fallback = CGPoint(x: screenFrame.width / 2, y: screenFrame.height - 4)
        let inBounds = a.flatMap { p in
            (p.x >= 0 && p.x <= screenFrame.width && p.y >= 0 && p.y <= screenFrame.height) ? p : nil
        }
        anchor = inBounds ?? fallback
        cupImage = style == .steam
            ? Bundle.main.url(forResource: "MenuIcon", withExtension: "pdf").flatMap { NSImage(contentsOf: $0) }
            : nil
        super.init(frame: NSRect(origin: .zero, size: screenFrame.size))
        if style == .confetti { makeConfetti() }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Advance the clock; false when the animation is over.
    func advance() -> Bool { CACurrentMediaTime() - start < duration }

    private var t: CGFloat { CGFloat(min(max((CACurrentMediaTime() - start) / duration, 0), 1)) }

    private func makeConfetti() {
        let (cool, warm) = DurationDragOverlay.duotoneColors()
        let palette: [NSColor] = [cool, warm, .white,
                                  cool.blended(withFraction: 0.5, of: .white) ?? cool,
                                  warm.blended(withFraction: 0.5, of: .white) ?? warm]
        particles = (0..<140).map { _ in
            Particle(origin: anchor,
                     velocity: CGVector(dx: CGFloat.random(in: -380...380),
                                        dy: CGFloat.random(in: -520 ... -60)),
                     color: palette.randomElement() ?? warm,
                     size: CGFloat.random(in: 5...11),
                     spin: CGFloat.random(in: -6...6),
                     isRound: Bool.random())
        }
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        switch style {
        case .ripple:   drawRipple(ctx)
        case .edgeGlow: drawEdgeGlow(ctx)
        case .confetti: drawConfetti(ctx)
        case .steam:    drawSteam(ctx)
        case .none:     break
        }
    }

    /// Ease helpers shared by the styles.
    private func easeOut(_ x: CGFloat) -> CGFloat { 1 - pow(1 - min(max(x, 0), 1), 3) }
    /// 0→1→0 envelope: quick fade-in, hold, gentle fade-out over the final `tail`.
    private func envelope(fadeIn: CGFloat, tail: CGFloat) -> CGFloat {
        let x = t
        if x < fadeIn { return easeOut(x / fadeIn) }
        if x > 1 - tail { return max(0, (1 - x) / tail) }
        return 1
    }

    /// Three staggered rings expanding out of the cup, cool→warm→cool.
    private func drawRipple(_ ctx: CGContext) {
        let (cool, warm) = DurationDragOverlay.duotoneColors()
        let colors = [cool, warm, cool]
        let elapsed = t * duration
        for i in 0..<3 {
            let local = (elapsed - Double(i) * 0.28) / 1.5
            guard local > 0, local < 1 else { continue }
            let e = easeOut(CGFloat(local))
            let radius = 24 + e * 360
            let alpha = (1 - CGFloat(local)) * 0.85
            let rect = NSRect(x: anchor.x - radius, y: anchor.y - radius, width: radius * 2, height: radius * 2)
            // Soft ring: a wide faint pass under a thin bright one.
            for (width, a) in [(14.0, 0.25), (5.0, 1.0)] {
                ctx.saveGState()
                ctx.setStrokeColor(colors[i].withAlphaComponent(alpha * a).cgColor)
                ctx.setLineWidth(width * (1.2 - e * 0.7))
                ctx.strokeEllipse(in: rect)
                ctx.restoreGState()
            }
        }
    }

    /// The drag band's scrolling duotone, wrapped around the screen edge and breathed in/out.
    private func drawEdgeGlow(_ ctx: CGContext) {
        let alpha = envelope(fadeIn: 0.22, tail: 0.35)
        guard alpha > 0 else { return }
        let inset: CGFloat = 5
        let path = CGPath(roundedRect: bounds.insetBy(dx: inset, dy: inset),
                          cornerWidth: 14, cornerHeight: 14, transform: nil)
        let gradient = DurationDragOverlay.bandGradient(phase: t * 1.6)
        for (width, a) in [(44.0, 0.08), (28.0, 0.14), (14.0, 0.26), (6.0, 0.65)] {
            let outline = path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
            ctx.saveGState()
            ctx.addPath(outline); ctx.clip()
            ctx.setAlpha(a * alpha)
            gradient.draw(from: NSPoint(x: 0, y: 0), to: NSPoint(x: bounds.width, y: bounds.height), options: [])
            ctx.restoreGState()
        }
    }

    /// Ballistic confetti out of the cup; fades over the last 0.6s.
    private func drawConfetti(_ ctx: CGContext) {
        let elapsed = CGFloat(t) * CGFloat(duration)
        let fade = envelope(fadeIn: 0.03, tail: 0.22)
        let gravity: CGFloat = -640
        for p in particles {
            let x = p.origin.x + p.velocity.dx * elapsed
            let y = p.origin.y + p.velocity.dy * elapsed + 0.5 * gravity * elapsed * elapsed
            guard x > -20, x < bounds.width + 20, y > -20 else { continue }
            ctx.saveGState()
            ctx.translateBy(x: x, y: y)
            ctx.rotate(by: p.spin * elapsed)
            ctx.setFillColor(p.color.withAlphaComponent(fade).cgColor)
            let r = NSRect(x: -p.size / 2, y: -p.size / 2, width: p.size, height: p.size * (p.isRound ? 1.0 : 0.55))
            p.isRound ? ctx.fillEllipse(in: r) : ctx.fill(r)
            ctx.restoreGState()
        }
    }

    /// A gentle ghost cup mid-screen with three swaying steam wisps — a quiet "coffee's done".
    private func drawSteam(_ ctx: CGContext) {
        let alpha = envelope(fadeIn: 0.25, tail: 0.35)
        guard alpha > 0 else { return }
        let center = CGPoint(x: bounds.width / 2, y: bounds.height * 0.42)
        let cupSize: CGFloat = 150

        if let cup = cupImage {
            let rect = NSRect(x: center.x - cupSize / 2, y: center.y - cupSize / 2, width: cupSize, height: cupSize)
            ctx.saveGState()
            ctx.setAlpha(alpha * 0.5)
            cup.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            ctx.restoreGState()
        }

        // Wisps rise from just above the cup, swaying with a slow sine and thinning out.
        let phase = CGFloat(t) * 4.5
        let (cool, _) = DurationDragOverlay.duotoneColors()
        for i in 0..<3 {
            let fi = CGFloat(i)
            let baseX = center.x + (fi - 1) * 26
            let rise = 90 + fi * 18
            let path = CGMutablePath()
            path.move(to: CGPoint(x: baseX, y: center.y + cupSize * 0.42))
            for step in 1...3 {
                let s = CGFloat(step) / 3
                let sway = sin(phase + fi * 1.9 + s * 3.1) * 14 * s
                path.addLine(to: CGPoint(x: baseX + sway, y: center.y + cupSize * 0.42 + rise * s))
            }
            ctx.saveGState()
            let wisp = cool.blended(withFraction: 0.7, of: NSColor.white) ?? NSColor.white
            ctx.setStrokeColor(wisp.withAlphaComponent(alpha * 0.5).cgColor)
            ctx.setLineWidth(5)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }
}
