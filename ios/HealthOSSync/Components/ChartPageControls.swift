import Charts
import SwiftUI
import UIKit

// What the web's chart pages (Vitals, Body, Sleep) share from src/ui/ui.tsx: the day picker, the range picker and the
// page's tabs. Here once, so slices H, I and J build their pages from the same pieces. A page keeps its own selection;
// its first one comes from its route's query (`dashboard.request(for:)` on a tab, the `query` its init gets under More).
// On a page split on the iPhone Duo's fold each keeps to one side (D10): the tabs to the leading side, the range and day
// pickers no wider than the narrower side. They read the page's fold, so put them in the page's content, full width
// (the tabs) or in a full-width header row (the pickers).

/// A chart page's range (RANGES in src/ui/ui.tsx): 7 days to a year, and Day once the page has hourly data (DAY_RANGE).
struct ChartRange: Hashable, Identifiable {
    let days: Int
    let label: String
    var id: Int { days }

    /// 7 days, 30 days, 90 days, 1 year.
    static let standard = [ChartRange(days: 7, label: "7 days"), ChartRange(days: 30, label: "30 days"),
                           ChartRange(days: 90, label: "90 days"), ChartRange(days: 365, label: "1 year")]
    /// One day by the hour: its value in the shared range (DAY); a page without a Day view reads it as 30 days.
    static let day = ChartRange(days: 1, label: "Day")
    /// Day first, then the standard ranges.
    static let withDay = [day] + standard
}

/// One of a few, side by side (.seg): the options in a well, the chosen one raised. An option with an icon shows only
/// that; its label is read out. One row where they fit; at the largest text sizes they wrap onto more rows inside the
/// well, never breaking a label or hiding one off the edge.
struct Segmented<Value: Hashable>: View {
    struct Option {
        let value: Value
        let label: String
        var icon: String?
    }

    let label: String
    @Binding var value: Value
    let options: [Option]
    @Environment(\.duoFold) private var fold
    @Environment(\.duoContentWidth) private var contentWidth
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, value: Binding<Value>, options: [Option]) {
        self.label = label
        _value = value
        self.options = options
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            well(HStack(spacing: 0) { choices }).fixedSize()
            well(WrapLayout(spacing: 0, lineSpacing: 0) { choices }).fixedSize(horizontal: false, vertical: true)
        }
        // On a page split on the fold (the iPhone Duo open), never wider than the narrower side, so wherever its row
        // puts it (trailing, after the page's line, or under it) it sits wholly on one side. Elsewhere this changes
        // nothing.
        .atMost(contentWidth.flatMap { fold.narrowerSide(width: $0) })
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .sensoryFeedback(.selection, trigger: value)
    }

    private var choices: some View {
        ForEach(options, id: \.value) { option in
            let on = option.value == value
            let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
            Button { value = option.value } label: {
                Group {
                    if let icon = option.icon { Image(systemName: icon).font(.system(size: 14, weight: .medium)) } else { Text(option.label) }
                }
                .font(.app(.small, weight: .medium))
                .foregroundStyle(on && isEnabled ? Palette.ink : Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background { if on { shape.fill(Palette.surface).overlay(shape.strokeBorder(Palette.mark)) } }
                // The well's own edge counts as the option's, so each answers to a finger 44 points tall.
                .padding(.vertical, 5).contentShape(Rectangle()).padding(.vertical, -5)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(option.label)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private func well(_ choices: some View) -> some View {
        choices.padding(3).background(Palette.line, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
    }
}

/// At most `width` wide, and no wider than its content: `.frame(maxWidth:)` would fill that width and centre a small
/// control in it, away from the edge its row puts it at.
private struct AtMost: Layout {
    let width: CGFloat

    private func capped(_ proposal: ProposedViewSize) -> ProposedViewSize { .init(width: proposal.width.map { min($0, width) }, height: proposal.height) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(capped(proposal)) ?? .zero
        return CGSize(width: min(size.width, width), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private extension View {
    /// nil: as wide as it likes.
    func atMost(_ width: CGFloat?) -> some View { AtMost(width: width ?? .infinity) { self } }
}

/// The range picker (RangePicker). Bind it to `dashboard.rangeDays` so the range follows the person from page to page,
/// as the web's does in a session.
struct RangeFilters: View {
    @Binding var days: Int
    var ranges: [ChartRange] = ChartRange.standard

    var body: some View {
        Segmented("How far back", value: $days, options: ranges.map { .init(value: $0.days, label: $0.label) })
    }
}

/// One of a page's tabs (Overview, Stages, Trends…): its id is the route's `tab` query (#/sleep?tab=stages).
struct PageTab: Hashable, Identifiable {
    let id: String
    let label: String
}

/// A page's tabs (Tabs in src/ui/ui.tsx): words, the chosen one in ink over the accent. They scroll sideways when they
/// don't fit, never wrapping a label.
struct PageTabs: View {
    let tabs: [PageTab]
    @Binding var selection: String
    /// What the tabs are, for VoiceOver ("Sleep sections").
    let label: String
    /// More rows instead of scrolling sideways, for tabs of any number (Family's people).
    var wraps = false

    @Environment(\.duoFold) private var fold

    var body: some View {
        Group {
            if fold.splits || wraps {
                // On a page split on the fold, the tabs keep to the leading side (`duoOneSide`): one row where they
                // fit, and at the largest text sizes more rows there, so no tab is hidden past the fold or cut off at it.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { words }.fixedSize()
                    WrapLayout(spacing: 24, lineSpacing: 0) { words }.fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // A tab is pressed up to 8 pt past its word, which mustn't reach the fold.
                .padding(.trailing, fold.splits ? 8 : 0)
            } else {
                // Elsewhere they're as they were: one row that scrolls sideways when it doesn't fit.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 24) { words }
                }
            }
        }
        .duoOneSide()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var words: some View {
        ForEach(tabs) { tab in
            let on = tab.id == selection
            Button { selection = tab.id } label: {
                Text(tab.label)
                    .font(.app(.text, weight: .medium))
                    .foregroundStyle(on ? Palette.ink : Palette.muted)
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .overlay(alignment: .bottom) { if on { Rectangle().fill(Palette.accent).frame(height: 2) } }
                    .contentShape(Rectangle().inset(by: -8))
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// The day being shown, which opens a calendar, with the one before and after it (DayNav). `date` nil is today; the next
/// day never passes today. `long`: "Tuesday, December 22", where there's room.
struct DayNav: View {
    let today: String
    @Binding var date: String?
    var long = false
    @State private var picking = false
    @Environment(\.duoFold) private var fold
    @Environment(\.duoContentWidth) private var contentWidth

    /// The first day a calendar goes back to.
    private static let first = "2000-01-01"

    static func words(_ day: String, today: String, long: Bool) -> String {
        let near = day == today ? "Today" : day == Day.add(today, -1) ? "Yesterday" : nil
        return long ? "\(near ?? Fmt.day(day, "EEEE")), \(Fmt.day(day, "MMMMd"))" : near ?? Fmt.day(day, "EEEMMMd")
    }

    var body: some View {
        let day = date ?? today
        HStack(spacing: 0) {
            Button { picking = true } label: {
                Text(Self.words(day, today: today, long: long))
                    .font(.app(.text, weight: .medium))
                    .underline(pattern: .dot, color: Palette.mark)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Go to a day")
            .padding(.trailing, 4)
            IconButton("chevron.left", "Previous day") { date = Day.add(day, -1) }.disabled(day <= Self.first)
            IconButton("chevron.right", "Next day") { go(Day.add(day, 1)) }.disabled(day >= today)
        }
        // On a page split on the fold, never wider than the narrower side (put it in the header's trailing group, or as
        // its own leading and trailing groups); elsewhere this changes nothing.
        .atMost(contentWidth.flatMap { fold.narrowerSide(width: $0) })
        .popover(isPresented: $picking) {
            DatePicker("Go to a day", selection: Binding(get: { Fmt.chartDate(day) }, set: { go(Day.of($0)); picking = false }),
                       in: Fmt.chartDate(Self.first)...Fmt.chartDate(today), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .tint(Palette.accent)
                .padding(12)
                .frame(minWidth: 320)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(Palette.surface)
        }
    }

    private func go(_ day: String) { date = day >= today ? nil : day }
}

// MARK: - Picking a point without stopping the page's scroll

extension View {
    /// Picks a Swift Charts chart's point under a tap, or under a finger moved sideways along the chart, as the web's
    /// charts do on a phone (touch-action: pan-y): a drag that starts up or down scrolls the page instead of picking.
    /// Swift Charts' own `chartXSelection` takes every drag that starts on the chart, so a page couldn't be scrolled from
    /// one. The pick stays when the finger lifts; a tap on another bar moves it.
    func chartScrub<Value: Plottable>(_ selection: Binding<Value?>) -> some View {
        chartOverlay { proxy in
            GeometryReader { geo in
                let plot = proxy.plotFrame.map { geo[$0] } ?? CGRect(origin: .zero, size: geo.size)
                let pick: (CGPoint) -> Void = { point in
                    if let value = proxy.value(atX: point.x - plot.minX, as: Value.self) { selection.wrappedValue = value }
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { pick($0.location) })
                    .modifier(SidewaysScrub(moved: pick))
            }
        }
    }
}

/// When a drag on a chart picks points rather than scrolling the page: when it starts more sideways than up or down.
enum ChartScrub {
    static func isSideways(_ velocity: CGPoint) -> Bool { abs(velocity.x) > abs(velocity.y) }
}

/// A sideways drag that picks as it goes (iOS 18 and later, where UIKit's pan can decline a drag that goes up or down
/// and leave it to the scroll view); on iOS 17, a tap picks.
private struct SidewaysScrub: ViewModifier {
    let moved: (CGPoint) -> Void

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.gesture(SidewaysPan(moved: moved))
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let moved: (CGPoint) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: moved(context.converter.localLocation)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Up or down: the pan steps aside, and the page scrolls.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            return ChartScrub.isSideways(pan.velocity(in: pan.view))
        }
    }
}
