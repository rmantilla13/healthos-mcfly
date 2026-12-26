import Charts
import SwiftUI

/// What was going on at one minute of a day, from its events and its hourly readings (the web's src/charts/scrub.ts).
/// Every figure is a real reading, or a running total of them, and says which hour it covers; nothing is spread across an
/// hour or guessed between readings.
enum TimelineScrub {
    static let dayMinutes = 1440
    /// The shortest an event is drawn, in minutes, so a brief session can still be seen.
    static let minDrawn = 12

    /// "07:05"; 1440 is "24:00", the end of the day.
    static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    /// How far the marker goes: the whole day for a past day; up to now for today, but never short of the last hour with
    /// readings (the phone's clock and the person's saved time zone can disagree).
    static func scrubMax(isToday: Bool, nowMinute: Int, asOf: Int?) -> Int {
        isToday ? min(dayMinutes, max(nowMinute, (asOf ?? 0) * 60)) : dayMinutes
    }

    /// The phone's minute of `day` at `date`; 1440 once the phone's date has moved past it (until the summary catches up).
    static func nowMinute(_ date: Date, day: String) -> Int {
        if Day.of(date) > day { return dayMinutes }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// An event's minutes on `date`, as recorded (clipped to the day: a night that began the evening before starts at 0)
    /// and as drawn (at least `minDrawn` wide).
    static func span(_ e: TimelineEvent, date: String) -> (from: Int, to: Int, drawnTo: Int) {
        let from = e.start.prefix(10) < date ? 0 : Fmt.minutesOfDay(e.start)
        let to = e.end.prefix(10) > date ? dayMinutes : Fmt.minutesOfDay(e.end)
        return (from, to, max(to, from + minDrawn))
    }

    /// The events going on at a minute of `date`, by their recorded start and end (not as drawn).
    static func events(at minute: Int, in events: [TimelineEvent], date: String) -> [TimelineEvent] {
        let t = "\(date)T\(clock(min(minute, dayMinutes - 1)))"
        return events.filter { $0.start.prefix(16) <= t && t < $0.end.prefix(16) }
    }

    /// Heart rate in the hour holding the marker.
    enum Heart: Equatable {
        /// `partial`: today's last synced hour, which may still be filling up.
        case reading(hour: Int, average: Double, partial: Bool)
        /// No reading in that hour.
        case missing(hour: Int)
        /// Today, after the last hour the phone has sent.
        case pending
        /// No reading at all that day (so far, for today).
        case empty

        var average: Double? { if case let .reading(_, average, _) = self { average } else { nil } }

        /// Which hour it's the average of, or what comes after "None".
        func words(isToday: Bool) -> String {
            switch self {
            case let .reading(hour, _, partial): partial ? "average since \(DayMath.hourLabel(hour))" : "average, \(DayMath.hourLabel(hour)) to \(DayMath.hourLabel(hour + 1))"
            case .pending: "synced yet for this hour"
            case let .missing(hour): "from \(DayMath.hourLabel(hour)) to \(DayMath.hourLabel(hour + 1))"
            case .empty: isToday ? "yet today" : "that day"
            }
        }
    }

    /// A total (steps, active energy) up to the marker.
    enum Total: Equatable {
        /// The running total over whole hours, by `at` o'clock (0 to 24), against the typical total by then.
        case by(at: Int, value: Double, typical: Double?)
        /// Today, with the marker past every synced reading: the total so far, which may end part-way through an hour, so
        /// there's no typical to compare it with.
        case soFar(Double)
        /// Nothing recorded that day (so far, for today).
        case empty

        var value: Double? {
            switch self {
            case let .by(_, value, _), let .soFar(value): value
            case .empty: nil
            }
        }

        func words(isToday: Bool) -> String {
            switch self {
            case .empty: isToday ? "yet today" : "that day"
            case .soFar: "so far today"
            case let .by(at, _, typical): (at == 24 ? "in the whole day" : "by \(DayMath.hourLabel(at))") + (typical.map { ", usually \(Fmt.number($0))" } ?? "")
            }
        }
    }

    /// `live` is the resting position: now for today, when heart rate is the latest reading and the totals are so far; the
    /// end of the day for a past day.
    static func heart(_ day: DayData, minute: Int, live: Bool) -> Heart? {
        guard let hours = day.heartRate?.hours else { return nil }
        let through = DayMath.through(date: day.date, today: day.today, asOf: day.asOf)
        let latest = DayMath.lastReading(hours, through: through)
        guard let through, let hour = live ? latest : min(23, minute / 60) else { return .empty }
        if hour > through { return .pending }
        guard let average = hours[hour] else { return .missing(hour: hour) }
        return .reading(hour: hour, average: average, partial: day.date == day.today && hour == day.asOf)
    }

    static func total(_ series: DaySeries?, _ day: DayData, minute: Int, live: Bool) -> Total? {
        guard let series else { return nil }
        // A day where this metric has no hours at all says so, rather than counting up zeros.
        guard let through = DayMath.through(date: day.date, today: day.today, asOf: day.asOf), DayMath.lastReading(series.hours, through: through) != nil else { return .empty }
        let run = DayMath.cumulative(series.hours, through: through)
        // Today's last synced hour may still be filling up; the hours before it are whole.
        let whole = day.date == day.today ? through - 1 : 23
        let at = live ? 24 : min(24, minute / 60)
        if at - 1 > whole { return .soFar(run[through] ?? 0) }
        return at == 0 ? .by(at: 0, value: 0, typical: nil) : .by(at: at, value: run[at - 1] ?? 0, typical: series.typical[at - 1])
    }

    /// Said when the hours don't add up to the day's own step count: WHOOP sends no hours, or not all were sent yet. Small
    /// rounding differences don't count.
    static func stepNote(_ day: DayData?) -> String? {
        guard let steps = day?.steps, let total = steps.total else { return nil }
        let sum = steps.hours.reduce(0) { $0 + ($1 ?? 0) }
        guard total.value > sum * 1.01 + 1 else { return nil }
        return total.source == "whoop"
            ? "Steps by the hour are from your iPhone or Apple Watch. WHOOP counted \(Fmt.number(total.value)) for the day."
            : "The hours here add up to \(Fmt.number(sum)) steps. The day's count is \(Fmt.number(total.value))."
    }
}

/// A day from midnight to midnight (the web's src/components/home/Timeline.tsx). Pick a moment and it says what was going
/// on then: that hour's heart rate, and the steps and energy by then.
struct TimelinePanel: View {
    let timeline: Summary.Timeline
    /// The day the page shows. The timeline is the latest day with anything on it, when that one has nothing.
    let day: String
    let today: String
    /// The heart rate of the hour picked, so the body's heart keeps its pace; nil at rest.
    let onHeart: (Double?) -> Void
    @State private var hours = Loaded<DayData?>()
    /// The minute picked; nil is now, or the end of a day that's over.
    @State private var picked: Int?

    private var isToday: Bool { timeline.date == today }

    var body: some View {
        TimelineView(.everyMinute) { panel(now: TimelineScrub.nowMinute($0.date, day: timeline.date)) }
            .reads($hours, timeline.date) { try await $0.day(date: isToday ? nil : timeline.date) }
            .onChange(of: timeline.date) { picked = nil }
            .onDisappear { onHeart(nil) }
    }

    private func panel(now: Int) -> some View {
        let data = hours.data.flatMap { $0 }.flatMap { $0.date == timeline.date ? $0 : nil }
        let most = TimelineScrub.scrubMax(isToday: isToday, nowMinute: now, asOf: data?.asOf)
        let live = picked == nil
        let minute = min(picked ?? most, most)
        let heart = data.flatMap { TimelineScrub.heart($0, minute: minute, live: live) }
        let stats = data.map { figures($0, heart, minute: minute) } ?? []
        let going = TimelineScrub.events(at: minute, in: timeline.events, date: timeline.date)
        let when = !live ? Fmt.clockTime(TimelineScrub.clock(minute)) : isToday ? "Now" : "End of the day"
        let what = going.isEmpty ? "Nothing logged" : going.map(\.doing).joined(separator: " and ")
        return Panel("Timeline", note: timeline.date == day ? nil : Fmt.day(timeline.date, "EEEEMMMMd")) {
            WrapLayout(spacing: 8, lineSpacing: 2) {
                Text(when).font(.app(.text, weight: .semibold)).monospacedDigit()
                Text(what)
            }
            .font(.app(.text))
            .foregroundStyle(Palette.ink)
            .accessibilityElement(children: .combine)
            if !stats.isEmpty { Stats(items: stats) }
            track(minute: minute, most: most)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Time of day")
                .accessibilityValue((["\(when). \(what)"] + stats.map { "\($0.name): \($0.value) \($0.unit) \($0.note ?? "")" }).joined(separator: ". "))
                // An hour at a time: a swipe of VoiceOver's covers more than the 5 minutes a finger picks.
                .accessibilityAdjustableAction { pick(minute / 60 * 60 + ($0 == .increment ? 60 : minute % 60 == 0 ? -60 : 0), most: most) }
            if !timeline.events.isEmpty {
                WrapLayout(spacing: 16, lineSpacing: 0) {
                    ForEach(timeline.events) { e in
                        Button {
                            let span = TimelineScrub.span(e, date: timeline.date)
                            picked = min(most, (span.from + span.to) / 2)
                        } label: {
                            HStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 3).fill(e.color).frame(width: 10, height: 10)
                                Text("\(e.title), \(Fmt.clock(e.start)) to \(Fmt.clock(e.end))\(e.detail.map { " (\($0))" } ?? "")").multilineTextAlignment(.leading)
                            }
                            .font(.app(.small))
                            .foregroundStyle(Palette.muted)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(RowPress())
                    }
                }
            }
            if let note = TimelineScrub.stepNote(data) { Text(note).font(.app(.small)).foregroundStyle(Palette.muted) }
        } action: {
            // Always laid out, so nothing under the finger moves when it comes and goes.
            Button(isToday ? "Back to now" : "Back to the end") { picked = nil }
                .buttonStyle(.btn(small: true))
                .opacity(live ? 0 : 1)
                .disabled(live)
                .accessibilityHidden(live)
        }
        .sensoryFeedback(.selection, trigger: picked.map { $0 / 60 })
        .onChange(of: live ? nil : heart?.average) { onHeart($1) }
    }

    private func figures(_ data: DayData, _ heart: TimelineScrub.Heart?, minute: Int) -> [Stats.Item] {
        func item(_ name: String, _ value: Double?, _ unit: String, _ note: String) -> Stats.Item {
            Stats.Item(name: name, value: value.map { Fmt.number($0) } ?? "None", unit: value == nil ? "" : unit, note: note)
        }
        let steps = TimelineScrub.total(data.steps, data, minute: minute, live: picked == nil)
        let energy = TimelineScrub.total(data.activeEnergy, data, minute: minute, live: picked == nil)
        // Each hour is rounded, so at the end the day's own count stands: it's the one every other page shows.
        let count = picked == nil && TimelineScrub.stepNote(data) == nil ? data.steps?.total?.value : nil
        return [
            heart.map { item("Heart rate", $0.average, "bpm", $0.words(isToday: isToday)) },
            steps.map { item("Steps", $0.value.map { count ?? $0 }, "", $0.words(isToday: isToday)) },
            energy.map { item("Active energy", $0.value, "kcal", $0.words(isToday: isToday)) },
        ].compactMap { $0 }
    }

    /// The day as a bar with its events on it, and the marker, dragged sideways or put down with a tap.
    private func track(minute: Int, most: Int) -> some View {
        Chart {
            RectangleMark(xStart: at(0), xEnd: at(TimelineScrub.dayMinutes), yStart: .value("Track", 14), yEnd: .value("Track", 26))
                .foregroundStyle(Palette.line).cornerRadius(4)
            ForEach(timeline.events) { e in
                let span = TimelineScrub.span(e, date: timeline.date)
                RectangleMark(xStart: at(span.from), xEnd: at(span.drawnTo), yStart: .value("Track", 14), yEnd: .value("Track", 26))
                    .foregroundStyle(e.color).cornerRadius(3)
            }
            RectangleMark(x: at(minute), yStart: .value("Track", 0), yEnd: .value("Track", 40), width: .fixed(4)).foregroundStyle(Palette.ink)
        }
        .chartXScale(domain: 0...Double(TimelineScrub.dayMinutes))
        .chartYScale(domain: 0...40)
        .chartYAxis(.hidden)
        .chartXAxis {
            // The ends' labels stay inside the panel; the others stand under their hour.
            AxisMarks(values: [0.0, 1440]) { v in
                AxisValueLabel(anchor: v.index == 0 ? .topLeading : .topTrailing) { hour(v.index * 24).font(.axis) }
            }
            AxisMarks(preset: .aligned, values: [360.0, 720, 1080]) { v in AxisValueLabel { hour(v.index * 6 + 6).font(.axis) } }
        }
        .chartScrub(Binding(get: { nil }, set: { (at: Double?) in if let at { pick(Int((at / 5).rounded()) * 5, most: most) } }))
        .frame(height: 62)
    }

    private func hour(_ h: Int) -> Text { Text(DayMath.hourLabel(h)).foregroundStyle(Palette.muted) }

    /// Plotted as the Double `chartScrub` reads back: a chart of Ints answers nil when asked for one.
    private func at(_ minute: Int) -> PlottableValue<Double> { .value("Time", Double(minute)) }

    /// The last few minutes are now (or the end of the day).
    private func pick(_ minute: Int, most: Int) { picked = minute >= most - 4 ? nil : max(0, minute) }
}

private extension TimelineEvent {
    var doing: String { kind == "sleep" ? "Asleep" : kind == "nap" ? "Napping" : title }
    var color: Color { kind == "workout" ? Palette.data2 : kind == "mindful" ? Palette.data3 : Palette.accent }
}
