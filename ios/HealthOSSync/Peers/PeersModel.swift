import Foundation
import SwiftUI

// GET /api/peers (shared/peers.ts PeerData, server/peers.ts): where the person's own 30-day averages sit among a group
// of people their age who also take part. Only the group's rounded quartiles, its size as a range ("20+") and which
// quarter the person is in ever come back: never anyone's ids, names, exact count or own values, and the person is
// never in their own group. Read fresh each time it's shown, never kept on the phone.

/// One measurement from one source (shared/peers.ts PeerMetric). Read field by field: one the app can't read leaves the
/// others.
struct PeerMetric: Codable, Equatable, Identifiable {
    /// The group, rounded, with its size as a range: "20+" | "50+" | "100+".
    struct Group: Codable, Equatable {
        let size: String
        let median: Double
        let p25: Double
        let p75: Double
    }

    let metric: String
    let source: String
    /// Your 30-day average, rounded as the metric is shown; nil when you have none.
    let you: Double?
    let yourDays: Int
    /// "ready" | "gathering" | "not_enough_days"
    let status: String
    /// Which quarter you sit in (shared/peers.ts PeerBand), from the group's rounded figures. Only when ready.
    @Lossy var band: String?
    @Lossy var group: Group?

    var id: String { "\(metric)|\(source)" }
    /// The quarter, when the server named one the app knows.
    var quarter: Peers.Band? { band.flatMap(Peers.Band.init(rawValue:)) }

    private enum CodingKeys: String, CodingKey { case metric, source, you, yourDays, status, band, group }

    init(metric: String, source: String, you: Double?, yourDays: Int, status: String, band: String? = nil, group: Group? = nil) {
        self.metric = metric
        self.source = source
        self.you = you
        self.yourDays = yourDays
        self.status = status
        self.band = band
        self.group = group
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        metric = try c.decode(String.self, forKey: .metric)
        source = try c.decode(String.self, forKey: .source)
        you = try? c.decodeIfPresent(Double.self, forKey: .you)
        yourDays = (try? c.decodeIfPresent(Int.self, forKey: .yourDays)) ?? 0
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? ""
        _band = try c.decode(Lossy<String>.self, forKey: .band)
        _group = try c.decode(Lossy<Group>.self, forKey: .group)
    }
}

/// GET /api/peers. Not taking part: `reason` "off" (not ticked), "no_age" / "under_age" (it needs an age of 18 or
/// over) or "no_accounts" (a local healthOS without sign-in: there's nobody else). Taking part: the age group, the
/// window the averages cover, and a comparison per measurement the person has. `demo`: the local preview's made-up
/// group, never real people.
struct PeerData: Codable, Equatable {
    struct Window: Codable, Equatable {
        let from: String
        let to: String
    }

    let participating: Bool
    @Lossy var reason: String?
    @Lossy var ageBand: String?
    @Lossy var window: Window?
    @LossyArray var metrics: [PeerMetric]
    @Lossy var demo: Bool?

    init(participating: Bool, reason: String? = nil, ageBand: String? = nil, window: Window? = nil, metrics: [PeerMetric] = [], demo: Bool? = nil) {
        self.participating = participating
        self.reason = reason
        self.ageBand = ageBand
        self.window = window
        self.metrics = metrics
        self.demo = demo
    }

    /// Some measurement is waiting for enough people and none has a result yet: the web's banner above the rows.
    var gathering: Bool { metrics.contains { $0.status == "gathering" } && !metrics.contains { $0.status == "ready" } }
}

extension APIClient {
    /// GET /api/peers; nil from a server older than peer comparisons.
    func peers() async throws -> PeerData? { try await optional("/peers") }
}

extension Dashboard {
    /// The person's age-group comparison, computed by the server as it's asked (so turning it off shows at once); nil
    /// from a server without it. Never cached.
    func peers() async throws -> PeerData? { try await fetch { try await $0.peers() } }
}

/// What the comparison read last (the web's useApi('/peers')), in memory only and for one person on one server. A failure
/// shows until the next answer. A server that answers with its catch-all 404 (`read` gives nil) has no comparison, and
/// the panel hides.
@MainActor
@Observable
final class PeerReader {
    private(set) var data: PeerData?
    private(set) var error: String?
    /// The server predates comparisons.
    private(set) var missing = false
    /// Each read's number, so an older answer never replaces a newer one.
    private var reads = 0

    init(data: PeerData? = nil) { self.data = data }

    /// One read: `answer` is GET /api/peers (nil from a server without it).
    func read(_ answer: () async throws -> PeerData?) async {
        reads += 1
        let mine = reads
        do {
            let got = try await answer()
            guard mine == reads else { return }
            if let got {
                data = got
                error = nil
            } else {
                missing = true
            }
        } catch {
            guard mine == reads, !Task.isCancelled, !APIClient.isCancellation(error) else { return }
            self.error = PortraitWords.message(error)
        }
    }
}
