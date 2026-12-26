import Foundation
import Observation

/// What one open sheet has loaded and which range it shows (the web sheet's useApi and its two effects): the last
/// answer of any range stays up while another range loads, unless it's empty; an answer that's current for the range
/// on screen may move the range (SheetRanges); a server without the sheet hands over to the phone for good. Its answers
/// are kept in memory only and go with the sheet (built on the phone, the reads behind them also sit in the Dashboard's
/// shared caches: MetricSheetFallback).
@MainActor
@Observable
final class MetricSheetModel {
    /// The server's sheet for a range ending on a day (today when nil); nil when it has none for this metric.
    typealias FromServer = (MetricRange, String?) async throws -> MetricSheetData?
    /// The sheet built on the phone from what the server has (MetricSheetFallback).
    typealias OnPhone = (MetricRange, String?) async throws -> MetricSheetData

    let key: MetricKey
    /// The page's day, which the longer ranges end on; today when nil.
    let date: String?
    /// The day the hours are of: they can be looked at a day at a time.
    var day: String?
    private(set) var ranges: SheetRanges
    /// The last sheet that arrived, of any range.
    private(set) var data: MetricSheetData?
    /// `data` is the answer for the range on screen as it is now, not a copy kept from before.
    private(set) var current = false
    private(set) var loading = false
    private(set) var error: String?
    /// The server has no sheet for this metric: built on the phone from then on.
    private(set) var onPhone = false
    /// This sheet's answers by range and day, so going back to one shows it at once; read again after a sync.
    private var answers: [String: MetricSheetData] = [:]
    private var answersFor: Int?

    init(key: MetricKey, range: MetricRange?, date: String? = nil) {
        self.key = key
        (self.date, day) = (date, date)
        ranges = SheetRanges(key: key, asked: range)
    }

    var range: MetricRange { ranges.range }
    private var until: String? { range == .day ? day : date }
    /// What's asked for: another of these is another read.
    var asked: String { "\(range.rawValue)|\(until ?? "")" }

    /// The sheet on screen: not one about to move to a longer range, nor another range's empty one, nor, when what was
    /// asked for failed, another range's or another day's numbers.
    var shown: MetricSheetData? {
        guard let data, data.key == key, data.shows(asked: range, picked: ranges.picked),
              error == nil || (data.range == range && data.to == until ?? data.today) else { return nil }
        return data
    }

    /// Why a range the person didn't press is the pressed one.
    var note: String? { ranges.note(shown: shown) }

    func pick(_ range: MetricRange) { ranges.pick(range) }

    /// Loads the range on screen. `generation` is the dashboard's: after new data every range is read again, and what's on
    /// screen stays up until it is. A load the range moved on from, or one cancelled, changes nothing.
    func load(generation: Int, fromServer: FromServer, onPhone phone: OnPhone) async {
        let (range, until, asked) = (range, until, asked)
        if answersFor != generation {
            answers = [:]
            answersFor = generation
        } else if let hit = answers[asked] {
            data = hit
            current = true
            error = nil
            loading = false
            ranges.heard(hit, current: true)
            return
        }
        current = false
        loading = true
        error = nil
        do {
            var sheet: MetricSheetData?
            if !onPhone {
                sheet = try await fromServer(range, until)
                if sheet == nil { onPhone = true }
            }
            let answer: MetricSheetData
            if let sheet { answer = sheet } else { answer = try await phone(range, until) }
            guard !Task.isCancelled, asked == self.asked else { return }
            answers[asked] = answer
            data = answer
            current = true
            loading = false
            ranges.heard(answer, current: true)
        } catch {
            guard !Task.isCancelled, !APIClient.isCancellation(error), asked == self.asked else { return }
            self.error = Self.message(error)
            loading = false
        }
    }

    /// The server's own words, as the web shows them after "Couldn't load these readings."
    static func message(_ error: Error) -> String {
        switch error as? APIError {
        case .server(_, let message)?: message.isEmpty ? SheetWords.somethingWrong : message
        case .misconfigured(let message)?, .network(let message)?: message
        case .signInRequired?: APIError.signInRequired.localizedDescription
        case nil: error is DecodingError ? SheetWords.somethingWrong : error.localizedDescription
        }
    }
}
