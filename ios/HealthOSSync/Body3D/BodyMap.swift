import MetalKit
import SwiftUI

// The 3D body, with a point where each reading is taken or comes from (the web's src/body/BodyMap.tsx). Drag it
// sideways to turn it; choosing a point turns and leans in to it. It breathes at the person's own rate and its heart
// beats at theirs; with the heart or the wrist chosen, the beat travels down the arm, which is what a watch reads.

/// A reading's point on the body.
struct BodyPoint: Identifiable, Equatable {
    let id: String
    /// Without a place of its own (a score made from several readings) it has no point, and lights up `from`.
    var spot: Spot?
    var from: [Spot] = []
    let label: String
    /// What it reads now, beside its label.
    var note: String?
    var tone: Tone?

    init(id: String, spot: Spot?, from: [Spot] = [], label: String, note: String? = nil, tone: Tone? = nil) {
        (self.id, self.spot, self.from, self.label, self.note, self.tone) = (id, spot, from, label, note, tone)
    }

    /// A signal's point (pointOf). A reading from an earlier day says nothing about the one shown, so it isn't marked.
    init(_ signal: Signal, _ reading: Reading?, _ units: Units) {
        self.init(id: signal.id, spot: signal.spot, from: signal.from, label: signal.name,
                  note: reading.map { $0.written(units) + ($0.age > 0 ? ", \(Fmt.day($0.latest.date, "MMMd"))" : "") },
                  tone: reading == nil ? .quiet : reading?.tone)
    }
}

/// What the drawing reads each frame, and where the points are now.
@MainActor @Observable final class BodyStage {
    struct Shown: Equatable {
        var points: [BodyPoint] = []
        var chosen: String?
        var lit: String?
        var bpm = 60.0
        var breaths = 14.0
        var dark = false
        var still = false
    }
    struct Seat: Equatable {
        let at: CGPoint
        /// 0 behind the body or outside the picture, 1 facing you.
        let seen: Double
    }

    private(set) var seats: [String: Seat] = [:]
    @ObservationIgnored let mesh: BodyMesh
    @ObservationIgnored let renderer: BodyRenderer
    @ObservationIgnored private var shown = Shown()
    /// How far the person has turned it from the view chosen for them.
    @ObservationIgnored private var turned: Float = 0
    @ObservationIgnored private var dirty = true
    @ObservationIgnored private var camera: BodyCamera?
    @ObservationIgnored private var edges = SIMD2<Float>()
    @ObservationIgnored private var size = CGSize.zero
    @ObservationIgnored private var last = CACurrentMediaTime()
    @ObservationIgnored private var beat = 0.0
    @ObservationIgnored private var breath = 0.0

    init?(_ mesh: BodyMesh) {
        guard let renderer = BodyRenderer(mesh) else { return nil }
        self.mesh = mesh
        self.renderer = renderer
        renderer.frame = { [weak self] in self?.frame($0) }
    }

    func show(_ next: Shown) {
        guard next != shown else { return }
        // Choosing a point turns to it; new readings leave the body as the person turned it.
        if next.chosen != shown.chosen { turned = 0 }
        shown = next
        dirty = true
    }

    func turn(by radians: Float) {
        turned += radians
        dirty = true
    }

    /// Points can lie closer together than a fingertip, so the one meant is the nearest.
    func nearest(to p: CGPoint) -> String? {
        seats.filter { $0.value.seen >= 0.3 }
            .map { (id: $0.key, away: hypot($0.value.at.x - p.x, $0.value.at.y - p.y)) }
            .filter { $0.away <= 30 }
            .min { $0.away < $1.away }?.id
    }

    private func color(_ token: ColorToken) -> SIMD3<Float> { token.value(shown.dark ? .dark : .light).rgb }
    private func color(_ tone: Tone?) -> SIMD3<Float> {
        switch tone {
        case nil: color(.accent)
        case .quiet: color(.mark)
        case .watch: color(.watch)
        case .error: color(.error)
        }
    }

    /// The next frame, or nil while nothing has changed.
    func frame(_ size: CGSize) -> BodyDraw? {
        let now = CACurrentMediaTime()
        if size != self.size { (self.size, dirty) = (size, true) }
        let aspect = Float(size.width / size.height), still = shown.still
        func spot(_ id: String?) -> Spot? { id.flatMap { id in shown.points.first { $0.id == id }?.spot } }
        var target = BodyCamera.of(mesh, spot: spot(shown.chosen).flatMap { mesh.spots[$0] }, aspect: aspect)
        target.yaw += turned
        // It arrives turned a little and settles, once.
        var view = camera ?? {
            var first = BodyCamera.of(mesh, spot: nil, aspect: aspect)
            first.yaw = still ? 0 : -0.7
            return first
        }()
        let moving = view.apart(from: target) > 0.0005
        // Breathing alone needs half the frames; without motion, only a change draws at all.
        if camera != nil, !moving, !dirty, still || now - last < 0.03 { return nil }
        let seconds = min(0.1, now - last)
        last = now
        dirty = false
        let t: Float = still ? 1 : 1 - Float(exp(-seconds * 5.5))
        view = view.toward(target, t)
        // Where the body goes on past the picture, that edge fades out.
        let leaned = target.span <= mesh.tall
        let upper = target.look.y > mesh.tall / 2
        edges += (SIMD2(leaned && !upper ? 0.18 : 0, leaned && upper ? 0.18 : 0) - edges) * t
        if !still {
            beat = (beat + seconds * shown.bpm / 60).truncatingRemainder(dividingBy: 1)
            breath = (breath + seconds * shown.breaths / 60).truncatingRemainder(dividingBy: 1)
        }

        if camera == nil || camera != view || seats.count != shown.points.filter({ $0.spot != nil }).count { seat(view, aspect: aspect) }
        camera = view

        var draw = BodyDraw()
        let m = view.turn
        draw.turn = simd_float4x4(SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0), SIMD4(0, 0, 0, 1))
        draw.look = SIMD4(view.look, view.far)
        draw.light = SIMD4(color(.bodyLight), still ? 0 : 0.007 * Float(BodyRhythm.breath(breath)))
        draw.shade = SIMD4(color(.bodyShade), 0)
        draw.rim = SIMD4(color(.bodyRim), 0)
        (draw.edges.x, draw.edges.y) = (edges.x, edges.y)
        let glows = glows(at: now)
        withUnsafeMutableBytes(of: &draw.glow) { places in
            withUnsafeMutableBytes(of: &draw.glowColor) { colors in
                let places = places.bindMemory(to: SIMD4<Float>.self), colors = colors.bindMemory(to: SIMD4<Float>.self)
                for (i, g) in glows.prefix(4).enumerated() {
                    places[i] = SIMD4(g.at, g.size)
                    colors[i] = SIMD4(g.color, Float(g.strength))
                }
            }
        }
        return draw
    }

    /// The heart always; then the reading pointed at, lit the way it's measured.
    private func glows(at now: Double) -> [BodyGlow] {
        let still = shown.still
        var glows: [BodyGlow] = []
        let on = shown.points.first { $0.id == (shown.lit ?? shown.chosen) }
        let heart = shown.points.first { $0.spot == .heart }
        if let heart, let at = mesh.spots[.heart]?.at {
            glows.append(BodyGlow(at: at, color: color(heart.tone), size: 0.075, strength: 0.28 + (still ? 0.2 : 0.42 * BodyRhythm.beat(beat))))
        }
        // The lungs and a sleeper's head with each breath, the feet by turns, the rest steadily.
        if let on {
            for spot in on.from.isEmpty ? on.spot.map(BodyRhythm.together) ?? [] : on.from where spot != .heart {
                guard let at = mesh.spots[spot]?.at else { continue }
                let swell = switch spot {
                case _ where still || !on.from.isEmpty: 0.6
                case .lungLeft, .lungRight, .head: BodyRhythm.breath(breath)
                case .foot, .otherFoot where on.spot == .foot: sin(now * 1000 / 260 + (spot == .foot ? 0 : .pi)) * 0.5 + 0.5
                default: 0.7
                }
                glows.append(BodyGlow(at: at, color: color(on.tone), size: 0.07, strength: 0.2 + 0.6 * swell))
            }
        }
        // The way a beat goes from the heart to where a watch sits.
        let arm = [Spot.heart, .shoulder, .elbow, .wrist].compactMap { mesh.spots[$0]?.at }
        if !still, on?.spot == .heart || on?.spot == .wrist, beat < 0.6, arm.count == 4 {
            let along = beat / 0.6 * 3, leg = min(2, Int(along)), part = Float(along - Double(leg))
            glows.append(BodyGlow(at: arm[leg] + (arm[leg + 1] - arm[leg]) * part, color: color(heart?.tone), size: 0.045, strength: 0.75 * sin(beat / 0.6 * .pi)))
        }
        return glows
    }

    private func seat(_ view: BodyCamera, aspect: Float) {
        var next: [String: Seat] = [:]
        for p in shown.points {
            guard let spot = p.spot.flatMap({ mesh.spots[$0] }) else { continue }
            let at = view.place(spot, aspect: aspect)
            // A point behind the body, or out of the picture once it leans in, isn't there to press.
            let inside = at.x > 0.01 && at.x < 0.99 && at.y > 0.01 && at.y < 0.99
            next[p.id] = Seat(at: CGPoint(x: CGFloat(at.x) * size.width, y: CGFloat(at.y) * size.height),
                              seen: inside ? Double(min(1, max(0, (at.facing + 0.25) / 0.3))) : 0)
        }
        if next != seats { seats = next }
    }
}

struct BodyMap: View {
    let variant: FigureVariant
    var points: [BodyPoint] = []
    var chosen: String?
    /// The point whose reading is pointed at elsewhere on the page.
    var lit: String?
    /// Beats and breaths a minute.
    var bpm: Double?
    var breaths: Double?
    /// Left out for a body with no points, as a preview.
    var onChoose: ((String) -> Void)?

    @State private var stage: BodyStage?
    @State private var failed = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: BodyStage.Shown {
        .init(points: points, chosen: chosen, lit: lit, bpm: bpm ?? 60, breaths: breaths ?? 14, dark: scheme == .dark, still: reduceMotion)
    }

    var body: some View {
        ZStack {
            if let stage {
                BodyCanvas(stage: stage) { p in if let id = stage.nearest(to: p) { onChoose?(id) } }
                    .accessibilityElement()
                    .accessibilityLabel("Body")
                    .accessibilityHint("Swipe up or down to turn it.")
                    .accessibilityAdjustableAction { stage.turn(by: $0 == .increment ? 0.4 : -0.4) }
                    .transition(.opacity)
                BodyPoints(stage: stage, points: points, on: lit ?? chosen, onChoose: onChoose)
            } else if failed {
                Text("This phone can't draw the 3D body." + (points.isEmpty ? "" : " Every reading is listed beside it."))
                    .font(.app(.text)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: variant) {
            guard let mesh = await BodyMesh.of(variant), let next = BodyStage(mesh) else { return failed = true }
            next.show(shown)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.6)) { stage = next }
        }
        .onChange(of: shown) { _, now in stage?.show(now) }
    }
}

/// The dots, 44 points to press and 12 to see, and the name of the one lit. The canvas under them takes the press, so
/// a press between two goes to the nearer; VoiceOver gets each as a button.
private struct BodyPoints: View {
    let stage: BodyStage
    let points: [BodyPoint]
    let on: String?
    let onChoose: ((String) -> Void)?

    var body: some View {
        GeometryReader { geo in
            ForEach(points.filter { $0.spot != nil }) { p in
                if let seat = stage.seats[p.id], seat.seen >= 0.3 {
                    let lit = p.id == on
                    PointDot(tone: p.tone)
                        .scaleEffect(lit ? 1.35 : 1)
                        .animation(.easeOut(duration: 0.2), value: lit)
                        .frame(width: 44, height: 44)
                        .accessibilityElement()
                        .accessibilityLabel([p.label, p.note].compactMap { $0 }.joined(separator: " "))
                        .accessibilityAddTraits(lit ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { onChoose?(p.id) }
                        .accessibilityIdentifier("body-point-\(p.id)")
                        .position(seat.at)
                        .opacity(seat.seen)
                        .zIndex(lit ? 1 : 0)
                    if lit {
                        let left = seat.at.x > geo.size.width / 2
                        (Text(p.label).font(.app(.small, weight: .medium)).foregroundStyle(Palette.ink)
                            + Text(p.note.map { " \($0)" } ?? "").font(.app(.small)).foregroundStyle(Palette.muted))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Radius.panel, style: .continuous).strokeBorder(Palette.line))
                            .frame(width: max(0, (left ? seat.at.x : geo.size.width - seat.at.x) - 14), alignment: left ? .trailing : .leading)
                            .position(x: left ? (seat.at.x - 14) / 2 : (seat.at.x + 14 + geo.size.width) / 2, y: seat.at.y)
                            .opacity(seat.seen)
                            .accessibilityHidden(true)
                            .zIndex(2)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A reading's dot (.dot): the accent within your usual, the tone outside it.
private struct PointDot: View {
    let tone: Tone?

    var body: some View {
        Circle().fill(tone?.color ?? Palette.accent)
            .frame(width: 12, height: 12)
            .padding(2)
            .background(Palette.surface, in: Circle())
            .overlay(Circle().inset(by: -0.5).stroke(Palette.ink.opacity(0.18), lineWidth: 1))
    }
}

/// The Metal view itself. Only a sideways drag turns the body: the page still scrolls through it.
private struct BodyCanvas: UIViewRepresentable {
    let stage: BodyStage
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        stage.renderer.attach(to: view)
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap)))
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.stage = stage
        context.coordinator.onTap = onTap
        if view.delegate !== stage.renderer { view.delegate = stage.renderer }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var stage: BodyStage?
        var onTap: (CGPoint) -> Void = { _ in }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            stage?.turn(by: Float(g.translation(in: g.view).x) * 0.011)
            g.setTranslation(.zero, in: g.view)
        }

        @objc func tap(_ g: UITapGestureRecognizer) { onTap(g.location(in: g.view)) }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }
    }
}
