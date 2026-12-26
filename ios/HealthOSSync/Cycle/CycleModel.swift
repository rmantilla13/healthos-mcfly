import Foundation
import Observation

// The Cycle page's state (src/components/cycle/LogDay.tsx): the data read, today's taps and how saves went. All in
// memory, for the page on screen: never kept on disk, never logged, and gone with the page.

extension APIClient {
    /// Everything logged by hand on one day, in place of what was (POST /api/cycle/day). No fields clears the day.
    func logCycleDay(_ date: String, _ fields: CycleFields) async throws {
        struct Done: Decodable {}
        let _: Done = try await sendJSON("POST", "/cycle/day", Self.cycleDay(date, fields))
    }

    static func cycleDay(_ date: String, _ fields: CycleFields) throws -> [String: Any] {
        var body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(fields)) as? [String: Any] ?? [:]
        body["date"] = date
        return body
    }
}

@MainActor @Observable
final class CycleModel {
    typealias Change = (inout CycleFields) -> Void

    /// What the page asks of the server; tests put their own in.
    struct Calls {
        /// The person's cycle as it's stored right now, never a kept copy. nil from a server without it.
        var read: @MainActor () async throws -> CycleData?
        var write: @MainActor (_ date: String, _ fields: CycleFields) async throws -> Void
        /// Asked when a save is asked for: is it still that person's when its turn comes?
        var whose: @MainActor () -> (@MainActor () -> Bool)
        /// After a save, so Home's card has it too.
        var saved: @MainActor () -> Void

        static func live(_ dashboard: Dashboard) -> Calls {
            Calls(read: { try await dashboard.fetchForThisSession { try await $0.cycle(days: CycleWords.days) } },
                  write: { date, fields in try await dashboard.fetchForThisSession { try await $0.logCycleDay(date, fields) } },
                  whose: { let asked = dashboard.session; return { dashboard.stillCurrent(asked) } },
                  saved: { Task { await dashboard.refreshIfChanged(includeStatus: false) } })
        }
    }

    private(set) var data: CycleData?
    private(set) var loaded = false
    private(set) var error: String?

    /// What was tapped under Log today, over what's stored, until the server has it and has sent it back.
    private struct Tap { let id = UUID(); let change: Change }
    private var taps: [Tap] = []
    private(set) var saved = false
    private(set) var saveError: String?
    private var waiting = 0
    private var reads = 0

    private let calls: Calls
    /// Every save, from any Cycle page, one after the other.
    private static var last: Task<Void, Never>?

    init(calls: Calls) { self.calls = calls }

    func load() async {
        reads += 1
        let read = reads
        do {
            let fresh = try await calls.read()
            // A later read has asked since: that one's answer is the newer.
            guard read == reads else { return }
            data = fresh
            error = nil
            loaded = true
            if waiting == 0 { taps = [] }
        } catch {
            guard read == reads, !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = error.localizedDescription
            loaded = true
        }
    }

    /// Changes one day as it's stored right then. The server replaces the whole of what was logged by hand on a day, so
    /// a copy read earlier would undo what the tap before this one, the web or another phone put there since. One after
    /// the other, from the page or a day's sheet, so each finds the day as the one before it left it.
    func save(_ date: String, _ change: @escaping Change) async throws {
        let before = Self.last, calls = calls, still = calls.whose()
        let turn = Task { @MainActor in
            await before?.value
            guard still() else { throw CancellationError() }
            guard let now = try await calls.read(), now.enabled else { throw APIError.server(403, "Turn on cycle tracking in your Profile first.") }
            guard still() else { throw CancellationError() }
            var day = now.days.first { $0.day.date == date }?.manual ?? CycleFields()
            change(&day)
            try await calls.write(date, day)
        }
        Self.last = Task { _ = try? await turn.value }
        try await turn.value
    }

    /// After a save: this page's data again, and Home's.
    func refresh() async {
        await load()
        calls.saved()
    }

    // MARK: Log today

    var today: CycleLogDay? { data.flatMap { d in d.days.first { $0.day.date == d.today } } }
    /// Today as it's shown: what's stored, with the taps still on their way.
    var todayShown: CycleFields {
        var day = today?.manual ?? CycleFields()
        for tap in taps { tap.change(&day) }
        return day
    }
    var status: String { !saved && !taps.isEmpty ? "Saving…" : saved && saveError == nil ? "Saved" : "Each tap saves by itself." }

    /// One tap under Log today: shown at once, saved by itself, and taken back if that fails.
    func tap(_ change: @escaping Change) {
        guard let date = data?.today else { return }
        let tap = Tap(change: change)
        taps.append(tap)
        saved = false
        saveError = nil
        waiting += 1
        Task {
            do { try await save(date, change) } catch {
                taps.removeAll { $0.id == tap.id }
                if !(error is CancellationError) { saveError = "That didn't save, so it's back to what was logged before. \(error.localizedDescription)" }
            }
            waiting -= 1
            guard waiting == 0 else { return }
            saved = true
            await refresh()
        }
    }
}
