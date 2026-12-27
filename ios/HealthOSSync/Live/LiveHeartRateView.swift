import Charts
import SwiftUI
import UIKit

/// Live heart rate, opened from Home's heart rate. Streams only while it's open and the app is in front.
struct LiveHeartRateView: View {
    @State private var live = LiveHeartRate()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        SheetScaffold(title: "Live heart rate") {
            SensorPanel(live: live)
            Hairline()
            WatchPanel(live: live)
        }
        .onAppear { live.start() }
        .onDisappear { live.stop() }
        // Bluetooth stops in the background; pick the strap up again on return.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { live.start() } else if phase == .background { live.stop() }
        }
    }
}

// MARK: - WHOOP (or any Bluetooth heart rate sensor)

private struct SensorPanel: View {
    let live: LiveHeartRate

    /// How long a connection may take, or a stream may go quiet, before the panel explains what to check.
    private static let patience: TimeInterval = 8

    var body: some View {
        Panel(deviceName ?? "WHOOP", bare: true) {
            // Ticks every second: the reading ages, the chart scrolls, and help appears when things go quiet.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 12) { content(now: context.date) }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            small("The strap's live readings stay on this iPhone. They aren't saved or sent to healthOS.")
        } action: { EmptyView() }
    }

    private var deviceName: String? {
        switch live.sensor {
        case .connecting(let name, _), .streaming(let name), .reconnecting(let name, _), .failed(let name, _): name
        default: nil
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch live.sensor {
        case .off:
            Loading()
        case .bluetoothOff:
            Empty("Bluetooth is off", "Turn on Bluetooth in Control Center to connect to your WHOOP.") {}
        case .unauthorized:
            Empty("Bluetooth isn't allowed", "Let healthOS use Bluetooth to connect to your WHOOP's heart rate broadcast.") {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.btn)
            }
        case .unsupported:
            Empty("No Bluetooth here", "This device can't connect to a Bluetooth heart rate sensor.") {}
        case .choosing(let straps, let since):
            if straps.isEmpty {
                small("Looking for your WHOOP…")
            } else {
                Empty("Tap the strap you're wearing", "healthOS remembers it and connects to it by itself next time.") {
                    VStack(spacing: 0) {
                        ForEach(straps) { strap in PanelRow(strap.name, note: Self.whereIs(strap), open: { live.pick(strap.id) }) { EmptyView() } }
                    }
                }
            }
            // Give a strap that's already broadcasting a moment to show up before explaining.
            if now.timeIntervalSince(since) > 6 { broadcast(straps.isEmpty ? "Turn on Heart Rate Broadcast" : "Don't see yours?") }
        case .connecting(let name, let since):
            small("Connecting to \(name)…")
            if now.timeIntervalSince(since) > Self.patience {
                broadcast("Taking a while?")
                actions
            }
        case .reconnecting(let name, let since):
            Empty("Lost \(name)", "Reconnecting when it's back in range. Keep the strap near this iPhone.") {}
            chart(now: now)
            if now.timeIntervalSince(since) > Self.patience { actions }
        case .failed(let name, let connected):
            Notice(connected
                ? "No heart rate from \(name). It connected but didn't send one. If it's your WHOOP, check Heart Rate Broadcast is on, then try again."
                : "Couldn't connect to \(name). It may need pairing again: forget it under Bluetooth in Settings, then try again.", tone: .error, icon: "exclamationmark.circle") {}
            actions
        case .streaming(let name):
            reading(name: name, now: now)
        }
    }

    @ViewBuilder
    private func reading(name: String, now: Date) -> some View {
        let quiet = live.latest.map { now.timeIntervalSince($0.at) } ?? .infinity
        if live.noContact {
            Empty("\(name) isn't reading your pulse", "Make sure the strap sits snugly on your wrist or arm.") {}
        } else if let beat = live.latest, quiet <= 10 {
            VStack(alignment: .leading, spacing: 2) {
                BigValue(value: "\(beat.bpm)", unit: "bpm")
                small("Live, about once a second")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heart rate \(beat.bpm) beats per minute")
        } else {
            small("Waiting for \(name)…")
            if quiet > Self.patience * 2 { broadcast("Turn on Heart Rate Broadcast") }
        }
        chart(now: now)
        if !live.demo {
            Button("Choose another strap") { live.chooseAnother() }.buttonStyle(.btn(small: true))
        }
    }

    /// Telling straps apart: roughly how close, or that it's already connected to this iPhone.
    private static func whereIs(_ strap: LiveHeartRate.Strap) -> String? {
        if strap.connected { return "Connected to this iPhone" }
        return strap.rssi.map { $0 > -60 ? "Very close" : $0 > -75 ? "Nearby" : "Farther away" }
    }

    /// When a strap is slow, gone or silent: ask it again, or pick a different one.
    private var actions: some View {
        WrapLayout(spacing: 8, lineSpacing: 8) {
            Button("Try again") { live.tryAgain() }
            Button("Choose another strap") { live.chooseAnother() }
        }
        .buttonStyle(.btn)
    }

    /// How to turn on the broadcast, for when a strap doesn't show up or answer.
    private func broadcast(_ heading: String) -> some View {
        Empty(heading, "In the WHOOP app, open your strap's device settings and turn on heart rate broadcasting. Keep the strap close to this iPhone.") {
            small("Any Bluetooth heart rate strap works too. Broadcasting uses a little more of the strap's battery.")
        }
    }

    /// The last five minutes, on a fixed five-minute axis, with gaps left as gaps.
    @ViewBuilder
    private func chart(now: Date) -> some View {
        let start = now.addingTimeInterval(-LiveHeartRate.window)
        let shown = live.beats.filter { $0.at >= start }
        if shown.count > 1, let low = shown.map(\.bpm).min(), let high = shown.map(\.bpm).max() {
            let ticks = ChartMath.niceTicks(Double(low), Double(high))
            Chart(LiveHeartRate.runs(shown)) { run in
                // A lone reading between gaps is a dot; a stretch of them is a line.
                if run.beats.count == 1, let beat = run.beats.first {
                    PointMark(x: .value("Time", beat.at), y: .value("bpm", beat.bpm)).symbolSize(20)
                } else {
                    ForEach(run.beats) { beat in
                        LineMark(x: .value("Time", beat.at), y: .value("bpm", beat.bpm), series: .value("Run", run.id)).interpolationMethod(.monotone)
                    }
                }
            }
            .foregroundStyle(Palette.accent)
            .chartXScale(domain: start...now)
            .chartYScale(domain: (ticks.first ?? 0)...(ticks.last ?? 1))
            .chartXAxis(.hidden)
            .chartYAxis { ValueAxis(ticks: ticks, format: { v, _ in Fmt.number(v) }).marks }
            .frame(height: 120)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Heart rate over the last five minutes, from \(low) to \(high) beats per minute")
            small("Last \(Int(LiveHeartRate.window / 60)) minutes")
        }
    }
}

private func small(_ text: String) -> some View {
    Text(text).font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
}

// MARK: - Apple Watch (via Apple Health)

private struct WatchPanel: View {
    let live: LiveHeartRate
    @Environment(AppModel.self) private var sync: AppModel?
    @State private var asking = false

    var body: some View {
        Panel("Apple Watch", bare: true) {
            if let w = live.watch {
                // Ages in place without waiting for the next reading.
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    VStack(alignment: .leading, spacing: 2) {
                        BigValue(value: "\(w.bpm)", unit: "bpm")
                        small("\(Self.age(of: w.at, now: context.date)), from \(w.source)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                small("Your Watch sends heart rate to this iPhone every few minutes, so this is the newest reading, not a live one. New readings appear here as they arrive.")
            } else if live.watchNeedsAccess {
                Empty("Health access needed", "healthOS hasn't asked to read Apple Health on this iPhone yet.") {
                    Button("Allow Health access") {
                        asking = true
                        Task {
                            if let sync { await sync.requestHealthAccess() } else { try? await Health.shared.requestAuthorization() }
                            asking = false
                            live.restartWatch()
                        }
                    }
                    .buttonStyle(.btn)
                    .disabled(asking)
                }
            } else if live.watchLoaded {
                Empty("No recent heart rate", "Nothing from an Apple Watch in the last \(Int(LiveHeartRate.watchLookback / 3600)) hours. If you wear one, check healthOS may read heart rate in the Health app.") {}
            } else {
                Loading()
            }
        } action: { EmptyView() }
        // The app's own sync can ask for Health access while this is open: read again once it has.
        .onChange(of: sync?.healthRequested) { _, asked in
            if asked == true, live.watchNeedsAccess { live.restartWatch() }
        }
    }

    private static func age(of date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "Just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
