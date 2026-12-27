import SwiftUI

// What a resting heart rate and its variability look like (the web's src/body/Beats.tsx and beats.ts): a few heartbeats
// at the person's own pace, with gaps that differ by as much as theirs do. It's drawn from the two numbers, not from a
// recording, and says so.
enum BeatTimes {
    /// How long the example runs.
    static let seconds = 6.0
    /// Longer and shorter by turns, as breathing makes the gaps between beats.
    private static let sway = [0.2, 0.9, 0.1, -0.8, -0.3, 0.8, 0.4, -0.7, 0, 0.7]
    private static let mean = sway.reduce(0, +) / Double(sway.count)
    private static func rms(_ all: [Double]) -> Double { sqrt(all.reduce(0) { $0 + $1 * $1 } / Double(all.count)) }
    /// How much those differ from the next one (as RMSSD measures) and from their average (as SDNN does).
    private static let step = rms(zip(sway.dropFirst(), sway).map(-))
    private static let spread = rms(sway.map { $0 - mean })

    /// When each beat falls, in seconds. `vary`: the variability, in milliseconds, as the device measures it.
    static func of(bpm: Double, vary: Double = 0, sdnn: Bool = false) -> [Double] {
        guard bpm > 0 else { return [] }
        let by = vary / 1000 / (sdnn ? spread : step)
        var times = [30 / bpm]
        // A gap never runs backwards, whatever numbers a device sends.
        while times[times.count - 1] < seconds { times.append(times[times.count - 1] + max(0.2, 60 / bpm + by * (sway[(times.count - 1) % sway.count] - mean))) }
        return times.dropLast()
    }
}

struct Beats: View {
    let bpm: Double
    var vary: Double?
    /// SDNN (Apple Health's), not RMSSD.
    var sdnn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let times = BeatTimes.of(bpm: bpm, vary: vary ?? 0, sdnn: sdnn)
        let line = BeatLine(times: times, narrow: min(1, 60 / bpm))
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 2) {
                ZStack {
                    // The whole line, and over it the same one written at the pace it would be.
                    line.stroke(Palette.accent, lineWidth: 2).opacity(reduceMotion ? 1 : 0.35)
                    if !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                            let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6.6) / 6.6
                            line.stroke(Palette.accent, lineWidth: 2)
                                .mask(alignment: .leading) { GeometryReader { Rectangle().frame(width: $0.size.width * min(1, t / 0.91)) } }
                                .opacity(t < 0.91 ? 1 : (1 - t) / 0.09)
                        }
                    }
                }
                .frame(height: 44)
                if vary != nil {
                    GeometryReader { geo in
                        ForEach(Array(zip(times, times.dropFirst()).enumerated()), id: \.offset) { _, gap in
                            Text(Fmt.number(gap.1 - gap.0, 2)).font(.app(.small)).monospacedDigit().foregroundStyle(Palette.muted)
                                .fixedSize()
                                .position(x: (gap.0 + gap.1) / 2 / BeatTimes.seconds * geo.size.width, y: 9)
                        }
                    }
                    .frame(height: 18)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                }
            }
            .accessibilityHidden(true)
            Text(caption).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var caption: String {
        let about = vary.map {
            "\(Fmt.number($0)) ms means \(sdnn ? "the gaps between beats differ from their average" : "one gap between beats differs from the next") by about that much. These are in seconds."
        } ?? "\(Fmt.number(bpm)) beats a minute, over \(Fmt.number(BeatTimes.seconds)) seconds."
        return about + " An example, not a recording."
    }
}

/// The rise and fall of each pulse as a watch sees it, narrower when they come fast.
private struct BeatLine: Shape {
    let times: [Double]
    let narrow: Double

    func path(in rect: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.width * x / 600, y: rect.height * y / 44) }
        var p = Path()
        p.move(to: at(0, 40))
        for t in times {
            let x = t / BeatTimes.seconds * 600, w = narrow
            p.addLine(to: at(x - 6 * w, 40))
            p.addCurve(to: at(x + 7 * w, 8), control1: at(x, 40), control2: at(x + w, 8))
            p.addCurve(to: at(x + 18 * w, 27), control1: at(x + 13 * w, 8), control2: at(x + 12 * w, 27))
            p.addCurve(to: at(x + 40 * w, 40), control1: at(x + 24 * w, 27), control2: at(x + 26 * w, 40))
        }
        p.addLine(to: at(600, 40))
        return p
    }
}
