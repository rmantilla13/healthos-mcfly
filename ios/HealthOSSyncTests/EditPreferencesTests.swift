import SwiftUI
import XCTest
@testable import HealthOSSync

/// The welcome's steps again in edit mode, over the app, by its link (#/welcome on the web); leaving them comes back to
/// the page underneath.
@MainActor
final class EditPreferencesTests: XCTestCase {
    private var savedServer: String?

    override func setUp() async throws {
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        // Nothing listens here: Profile's own reads (keys, portraits, the comparison) fail at once and change nothing.
        Config.serverText = "http://127.0.0.1:9"
    }

    override func tearDown() async throws {
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    private func web(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else { throw XCTSkip("\(path) isn't next to the app") }
        return text
    }

    /// Sam, signed in, done with the welcome long ago, on Profile under More.
    private func samOnProfile(_ settings: String = #"{"perspective":"digital","age":40,"peerComparison":true}"#) throws -> Dashboard {
        let d = Dashboard()
        d.authMode = "required"
        d.account = AuthState.User(id: "u-sam", email: "sam@example.test", name: "Sam", role: "member")
        d.phase = .ready
        d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"user":{"id":"u-sam"},"settings":\#(settings)}"#.utf8)))
        d.open(.profile)
        return d
    }

    func testTheLinkOpensTheWelcomeToEdit() throws {
        XCTAssertTrue(try web("src/App.tsx").contains("page === 'welcome' ? 'edit' : null"))
        let d = try samOnProfile()
        XCTAssertNil(d.onboarding, "done with the welcome: nothing over Profile")
        XCTAssertTrue(d.open(url: try XCTUnwrap(URL(string: "healthos://welcome"))))
        XCTAssertEqual(d.onboarding, .edit, "the shell shows OnboardingView(mode: .edit) over the app")
        XCTAssertEqual(OnboardingFlow.startStep(onboarding: d.status?.settings?.onboarding, mode: .edit), .perspective, "from its first step")
        XCTAssertEqual(OnboardingFlow.answers(from: d.status?.settings).perspective, .digital, "with Sam's own answers")

        d.closeWelcome()
        XCTAssertNil(d.onboarding)
        XCTAssertEqual(d.tab, .more)
        XCTAssertEqual(d.paths[.more], [.profile])
    }

    /// A server older than the welcome (its status names no perspective) ignores what the welcome saves: nothing opens.
    func testAServerWithoutTheWelcomeHasNone() throws {
        let d = try samOnProfile(#"{"units":"metric"}"#)
        d.open(.welcome)
        XCTAssertNil(d.onboarding)
    }

    /// A new account's welcome isn't an edit: it shows as itself, and the link doesn't turn it into one.
    func testANewAccountsWelcomeStaysNew() throws {
        let d = try samOnProfile(#"{"perspective":"portrait","onboarding":2}"#)
        XCTAssertEqual(d.onboarding, .new)
        d.open(.welcome)
        XCTAssertEqual(d.onboarding, .new)
    }
}
