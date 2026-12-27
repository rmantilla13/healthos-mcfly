import SwiftUI

/// One workout's details (src/components/body/WorkoutCard.tsx): its own figures, the last few sessions of the same
/// sport, and a few general suggestions. Every figure is the workout's own; pace and speed are its duration divided by
/// its distance. Only the average and highest heart rate are recorded, so there's no trace or time in zones to show.
struct BodyWorkoutSheet: View {
    let workout: Workout
    /// The suggestions ticked, as "workout|suggestion".
    @Binding var ticked: Set<String>
    @Environment(Dashboard.self) private var dashboard
    @State private var list = Loaded<[Workout]>()

    var body: some View {
        let w = workout
        SheetScaffold(title: w.sport) {
            Text("\(Fmt.longDate(w.date)), \(Fmt.clock(w.start)) to \(Fmt.clock(w.end)). \(BodyWorkoutMath.from(w.source)).")
                .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            Stats(items: Self.stats(w, units: dashboard.units))
            if let list = list.data { sessions(list) } else { Loading(error: list.error, what: "your other workouts") { list.again += 1 } }
            if BodyWorkoutMath.suggestionsApply(w, now: Date()) { suggestions }
        }
        .reads($list) { d in try await d.fetchForThisSession { try await $0.bodyWorkouts(days: BodyWorkoutMath.days, date: w.date) } }
    }

    static func stats(_ w: Workout, units: Units) -> [Stats.Item] {
        let num = BodyWorkoutMath.num
        var items: [Stats.Item] = []
        if let m = num(w.distanceM) {
            let far = BodyWorkoutMath.distance(m, units: units, kind: .of(w.sport))
            items.append(.init(name: "Distance", value: Fmt.number(far.value, far.digits), unit: far.unit))
        }
        if let min = num(w.durationMin) { items.append(.init(name: "Duration", value: Fmt.duration(minutes: min))) }
        if let pace = BodyWorkoutMath.pace(w, units: units) {
            let parts = pace.text.split(separator: " ", maxSplits: 1).map(String.init)
            items.append(.init(name: pace.isSpeed ? "Average speed" : "Average pace", value: parts[0], unit: parts.count > 1 ? parts[1] : ""))
        }
        if let v = num(w.avgHr) { items.append(.init(name: "Average heart rate", value: Fmt.number(v), unit: "bpm")) }
        if let v = num(w.maxHr) { items.append(.init(name: "Highest heart rate", value: Fmt.number(v), unit: "bpm")) }
        if let v = num(w.energyKcal) { items.append(.init(name: "Energy", value: Fmt.number(v), unit: "kcal")) }
        if let v = num(w.strain) { items.append(.init(name: "Strain", value: Fmt.number(v, 1), unit: "of 21")) }
        // Apple Health's score: the person's own rating, else Apple Watch's estimate.
        if let v = num(w.effort) { items.append(.init(name: "Effort", value: Fmt.number(v), unit: "of 10")) }
        return items
    }

    /// The same sport's last few sessions, this one last: their distance when most have one, otherwise their time.
    @ViewBuilder private func sessions(_ list: [Workout]) -> some View {
        let units = dashboard.units, kind = BodySportKind.of(workout.sport), sport = workout.sport.lowercased()
        let recent = BodyWorkoutMath.recent(list, workout)
        if recent.count < 2 {
            Text("No other \(sport) sessions in the \(BodyWorkoutMath.days) days before to compare with.")
                .font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
        } else {
            let far = BodyWorkoutMath.barsByDistance(recent, latest: workout), title = far ? "Distance" : "Time"
            let unit = BodyWorkoutMath.distance(1000, units: units, kind: kind).unit
            let format: (Double) -> String = far ? { "\(Fmt.number($0, $0 >= 100 ? 0 : 1)) \(unit)" } : { Fmt.duration(minutes: $0) }
            let amount = { (w: Workout) in far ? BodyWorkoutMath.distance(BodyWorkoutMath.num(w.distanceM) ?? 0, units: units, kind: kind).value : BodyWorkoutMath.num(w.durationMin) ?? 0 }
            let points = Dictionary(grouping: recent, by: \.date).map { Point(date: $0.key, value: $0.value.map(amount).reduce(0, +)) }.sorted { $0.date < $1.date }
            ChartPanel(title: title, note: "Your last \(recent.count) \(sport) sessions, by day",
                       table: ChartTable(columns: ["Day", title], rows: points.map { [Fmt.day($0.date, "EEEMMMd"), format($0.value)] }), bare: true) {
                StackedBars(points: points, format: format, tick: { v, _ in far ? Fmt.number(v) : Fmt.duration(minutes: v) }, label: "\(title) of your last \(recent.count) \(sport) sessions", height: 160)
            }
        }
    }

    /// For a session that ended in the last 18 hours: for an older one they'd be beside the point.
    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("General suggestions").font(.app(.text, weight: .semibold)).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
            Text("Common ideas after a session like this, not personal or medical advice.").font(.app(.small)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            ForEach(BodyWorkoutMath.suggestions(workout)) { s in
                let key = "\(workout.id)|\(s.id)", on = ticked.contains(key)
                Button { if on { ticked.remove(key) } else { ticked.insert(key) } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 20)).foregroundStyle(on ? Palette.accent : Palette.muted).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.text).font(.app(.text)).foregroundStyle(Palette.ink)
                            Text(s.why).font(.app(.small)).foregroundStyle(Palette.muted)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPress())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
    }
}
