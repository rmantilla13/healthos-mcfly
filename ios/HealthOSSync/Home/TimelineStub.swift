import SwiftUI

// shortcut: stands in until the metric-sheet helper's TimelinePanel (Dashboard/TimelineScrub.swift) is merged, which deletes this file.
struct TimelinePanel: View {
    let timeline: Summary.Timeline
    let day: String
    let today: String
    let onHeart: (Double?) -> Void

    var body: some View { EmptyView() }
}
