import SwiftUI

/// What one read of the server has come to (the web's useApi): the last answer stays up while the next is on its way,
/// and after one that failed.
struct Loaded<T> {
    var data: T?
    var error: String?
    var loading = true
    /// Goes up to ask again after a failure.
    var again = 0
}

extension View {
    /// Reads into `to` now, and again whenever the dashboard loads anew or `key` changes. It belongs above a page's
    /// panes (P4), so a fold reads nothing again, on a view that goes with the person (`.id(dashboard.owner)`).
    func reads<T>(_ to: Binding<Loaded<T>>, _ key: some Equatable = 0, _ ask: @escaping @MainActor (Dashboard) async throws -> T) -> some View {
        modifier(Reads(to: to, key: key, ask: ask))
    }
}

extension Dashboard {
    /// Whose pages these are: another person or server starts them anew, so nothing read for the last one shows.
    var owner: String { "\(session.server)|\(session.count)" }
    /// The person's today, in their own time zone.
    var today: String { summary?.today ?? Day.today() }
}

private struct Reads<T, Key: Equatable>: ViewModifier {
    @Binding var to: Loaded<T>
    let key: Key
    let ask: @MainActor (Dashboard) async throws -> T
    @Environment(Dashboard.self) private var dashboard

    private struct ID: Equatable {
        let key: Key
        let again: Int
        let generation: Int
        let phase: Dashboard.Phase
    }

    func body(content: Content) -> some View {
        content.task(id: ID(key: key, again: to.again, generation: dashboard.generation, phase: dashboard.phase)) {
            if case .unavailable(let why) = dashboard.phase { (to.error, to.loading) = (why, false) }
            guard dashboard.phase == .ready else { return }
            to.loading = true
            do {
                let data = try await ask(dashboard)
                guard !Task.isCancelled else { return }
                (to.data, to.error, to.loading) = (data, nil, false)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError), !APIClient.isCancellation(error) else { return }
                (to.error, to.loading) = (error.localizedDescription, false)
            }
        }
    }
}
