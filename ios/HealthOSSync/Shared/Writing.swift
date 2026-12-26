import Foundation

/// How a reading is written (Writing in the web's MetricSheet.tsx): its number and unit apart, since the unit is set
/// smaller, both together, and the ticks beside a chart of it.
struct Writing {
    let number: (Double) -> String
    let unit: String
    let format: (Double) -> String
    let ticks: TickFormat

    init(metric: String, unit: String, number: @escaping (Double) -> String) {
        self.number = number
        self.unit = unit
        format = { number($0) + BigValue.suffix(unit) }
        // As many decimals as the steps between ticks need, so they never read "7h, 7h, 8h, 8h".
        ticks = metric == "steps" || metric == "active_energy" ? { v, _ in Fmt.compact(v) }
            : { v, step in Fmt.number(v, ChartMath.stepDigits(step)) + (metric == "sleep_hours" ? "h" : "") }
    }
}
