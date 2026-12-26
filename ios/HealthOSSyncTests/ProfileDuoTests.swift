import SwiftUI
import UIKit
import XCTest
@testable import HealthOSSync

/// Profile on iPhone Duo, drawn at the Duo's sizes with the fold put in: one column on the outer display, the inner
/// display upright and Split View; on the open Duo in landscape, the web's two columns on either side of the fold. Nothing
/// tappable on the fold, flat or active, at default text and AX3, and what Profile keeps (a sheet it opened, the password
/// form and what's typed in it) stays across a fold.
///
/// The person is made up (Sam, sam@example.test); nothing here reaches a server: the server is a port nothing listens
/// on, so Profile's own reads (keys, portraits, the comparison) fail at once and change nothing.
///
/// TEST_RUNNER_DUO_SHOTS=<folder> writes the pictures (`d-<tab>-<state>-<light|dark>[-<size>].png`).
@MainActor
final class ProfileDuoTests: XCTestCase {
    private var savedServer: String?

    override func setUp() async throws {
        savedServer = UserDefaults.standard.string(forKey: "serverURL")
        Config.serverText = "http://127.0.0.1:9"
    }

    override func tearDown() async throws {
        if let savedServer { UserDefaults.standard.set(savedServer, forKey: "serverURL") } else { UserDefaults.standard.removeObject(forKey: "serverURL") }
    }

    /// Sam, signed in on a server with everything Profile can show: how they're shown, the comparison, cards, the
    /// Family board, cycle tracking and nutrition.
    static func sam(signedIn: Bool = true) throws -> Dashboard {
        let d = Dashboard()
        d.authMode = "required"
        d.account = AuthState.User(id: "u-sam", email: "sam@example.test", name: "Sam", role: "member")
        d.phase = signedIn ? .ready : .signIn
        let settings = #"{"name":"Sam","stepGoal":10000,"units":"metric","perspective":"digital","age":40,"peerComparison":true,"#
            + #""hiddenCards":[],"familySharing":true,"cycleTracking":false,"sex":"female","nutrition":true,"nutritionNumbers":"all"}"#
        d.apply(status: try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"user":{"id":"u-sam","email":"sam@example.test"},"settings":\#(settings)}"#.utf8)))
        d.open(.profile)
        return d
    }

    /// Profile as the shell shows it under More, without the navigation stack (DuoSnapshot draws pages so). In the app
    /// the navigation bar sits over the page's top, and iOS 26's soft edge at the top of a scroll view lies under it;
    /// drawn with no bar, that edge would blur the page's first heading, so the drawings leave it out.
    static func page(_ d: Dashboard, query: [String: String] = [:], model: AppModel? = nil, draft: ProfileDraft? = nil) -> some View {
        ProfileScreen(query: query, draft: draft).environment(d).environment(model ?? AppModel()).modifier(NoTopScrollEdge())
    }

    private func page(_ tab: ProfileTab) throws -> some View { Self.page(try Self.sam(), query: ["tab": tab.rawValue]) }

    // MARK: Drawn, in each state

    func testEachTabInEachState() async throws {
        for tab in ProfileTab.allCases {
            for state in [DuoState.outer, .innerPortrait(), .innerLandscape(), .innerLandscape(foldActive: true), .innerSplit(bar: .trailing)] {
                for dark in [false, true] { try await DuoSnapshot.draw(try page(tab), as: state, dark: dark, name: "d-\(tab)") }
            }
        }
    }

    func testEachTabAtAX3() async throws {
        for tab in ProfileTab.allCases {
            for state in [DuoState.outer, .innerLandscape()] { try await DuoSnapshot.draw(try page(tab), as: state, typeSize: .accessibility3, name: "d-\(tab)") }
        }
    }

    /// Signed out: This iPhone alone, on the leading side when open, so the server can be changed there.
    func testSignedOut() async throws {
        let page = Self.page(try Self.sam(signedIn: false))
        for state in [DuoState.outer, .innerLandscape()] {
            try await DuoSnapshot.draw(page, as: state, name: "d-signed-out")
        }
    }

    // MARK: The fold

    /// Nothing tappable meets the fold, flat or active, the bar on either edge, at default text and AX3 (P6), at the top
    /// of each tab and at its end.
    func testNothingTappableOnTheFold() async throws {
        for tab in ProfileTab.allCases {
            for state in DuoState.folded {
                for size: DynamicTypeSize in [.large, .accessibility3] {
                    let host = try await DuoHost(try page(tab), as: state, typeSize: size)
                    defer { host.close() }
                    try await DuoFoldAssertions.assertNothingTappableOnTheFold(in: host)
                    for scroll in DuoScrollTests.verticalScrollViews(in: host.window) {
                        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: Self.end(of: scroll)), animated: false)
                    }
                    try await host.settle()
                    try await DuoFoldAssertions.assertNothingTappableOnTheFold(in: host)
                }
            }
        }
    }

    /// Open, the web's left column is wholly on the leading side of the fold and its right on the trailing side.
    func testTheTwoColumnsStandOnEitherSideOfTheFold() async throws {
        let host = try await DuoHost(try page(.you), as: .innerLandscape())
        defer { host.close() }
        let band = try XCTUnwrap(DuoFoldAssertions.band(.innerLandscape()))
        let figure = try await frame(of: "Your figure", in: host), photo = try await frame(of: "Your photo", in: host)
        XCTAssertLessThanOrEqual(figure.maxX, band.lowerBound)
        XCTAssertGreaterThanOrEqual(photo.minX, band.upperBound)
    }

    // MARK: What a fold keeps (P4, P14)

    /// The page's state stays across every band change and a fold: the password form open, with what's typed in it,
    /// although a fold swaps the page's one column for its two panes and back.
    func testStateSurvivesBandChange() async throws {
        let host = try await DuoHost(try page(.data), as: .outer)
        defer { host.close() }
        try await tap("changePassword", in: host)
        try await host.settle()
        let field = try XCTUnwrap(Self.secureField("Current password", in: host.window))
        field.becomeFirstResponder()
        field.insertText("kept-typed")
        field.resignFirstResponder()
        try await host.settle()
        for state: DuoState in [.innerLandscape(), .innerPortrait(), .innerLandscape(foldActive: true), .innerSplit(bar: .trailing), .outer] {
            try await host.set(state)
            let now = try XCTUnwrap(Self.secureField("Current password", in: host.window), "the form is still open in \(state)")
            XCTAssertEqual(now.text, "kept-typed", "\(state)")
        }
    }

    /// Closing Change password forgets what was typed and what came of it, as closing the form always has on every
    /// iPhone: the draft is the page's only so a fold doesn't close the open form.
    func testClosingThePasswordFormForgetsWhatWasTyped() async throws {
        let host = try await DuoHost(try page(.data), as: .outer)
        defer { host.close() }
        try await tap("changePassword", in: host)
        try await host.settle()
        let field = try XCTUnwrap(Self.secureField("Current password", in: host.window))
        field.becomeFirstResponder()
        field.insertText("typed-then-closed")
        field.resignFirstResponder()
        try await host.settle()
        try await tap("changePassword", in: host)
        try await host.settle()
        XCTAssertNil(Self.secureField("Current password", in: host.window), "closed")
        try await tap("changePassword", in: host)
        try await host.settle()
        let again = try XCTUnwrap(Self.secureField("Current password", in: host.window), "open again")
        XCTAssertEqual(again.text ?? "", "", "nothing kept from before it closed")
    }

    /// The draft itself: closing clears the three fields and the last line; opening keeps nothing from before.
    func testThePasswordDraftClearsWhenClosed() {
        let draft = ProfilePasswordDraft()
        draft.toggle()
        XCTAssertTrue(draft.open)
        draft.current = "a"
        draft.next = "b"
        draft.confirm = "c"
        draft.result = (false, "Your current password is wrong.")
        draft.toggle()
        XCTAssertFalse(draft.open)
        draft.toggle()
        XCTAssertTrue(draft.open)
        XCTAssertEqual([draft.current, draft.next, draft.confirm], ["", "", ""])
        XCTAssertNil(draft.result)
    }

    /// A sheet Profile opened stays up across a fold, the same sheet: it's the page's, above its panes (P4).
    func testASheetStaysUpAcrossAFold() async throws {
        let d = try Self.sam()
        d.availability.heard(ai: AiStatus(byok: true))
        let host = try await DuoHost(Self.page(d, query: ["tab": "ai"]), as: .outer)
        defer { host.close() }
        try await tap("manageChatbot", in: host)
        try await waitFor { host.controller.presentedViewController != nil }
        let sheet = try XCTUnwrap(host.controller.presentedViewController)
        for state: DuoState in [.innerLandscape(), .outer, .innerPortrait()] {
            try await host.set(state)
            XCTAssertTrue(host.controller.presentedViewController === sheet, "the same sheet is still up in \(state)")
        }
    }

    /// Build 23's check: from iOS 27.1 the keyboard's bar holds no Done (centred, it sat on the open Duo's fold), so the
    /// step goal (a number pad, no return key) puts its own Done beside the field while it's focused:
    /// inside the window, clear of the field, a full-size target, and gone once the keyboard is. Drawn tests run on 27.0,
    /// so the bar is turned off here as 27.1 has it.
    func testTheStepGoalsDoneSitsBesideIt() async throws {
        for state: DuoState in [.outer, .innerPortrait()] {
            for typeSize in SignInDuoTests.sizes {
                // Sam anew each time: a page that closes has the app look for its server.
                let d = try Self.sam()
                // Only the goal's own field: the targets' further down are the same.
                let host = try await DuoHost(Self.page(d, query: ["tab": "show"]).environment(\.duoKeyboardDoneInBar, false), as: state, typeSize: typeSize)
                let name = "\(state) at \(typeSize)"
                let fields = SignInDuoTests.textFields(in: host.window)
                fields.first?.becomeFirstResponder()
                var done: CGRect?, goal: CGRect?
                for _ in 0..<20 where done == nil {
                    try await host.settle()
                    let elements = try await host.elements()
                    done = elements.first { Self.identifier($0) == "fieldDone" }?.accessibilityFrame
                    goal = elements.first { Self.identifier($0) == "stepGoal" }?.accessibilityFrame
                }
                let frame = try XCTUnwrap(done, "the goal's Done is up, \(name)")
                let field = try XCTUnwrap(goal, name)
                XCTAssertFalse(frame.intersects(field), "Done \(frame) clear of the field \(field), \(name)")
                XCTAssertLessThanOrEqual(frame.maxX, host.window.bounds.width, "Done \(frame) inside the window, \(name)")
                XCTAssertGreaterThanOrEqual(frame.height, 44, name)
                host.window.endEditing(true)
                try await host.settle()
                let after = try await host.elements()
                XCTAssertNil(after.first { Self.identifier($0) == "fieldDone" }, "Done goes with the keyboard, \(name)")
                host.close()
            }
        }
    }

    /// The photo's picker stays up across a fold that swaps Profile's one column for its two panes, and what's typed and
    /// read stays with it: the page keeps them above the panes (P4).
    func testThePhotoPickerStaysAcrossAFold() async throws {
        let draft = ProfileDraft()
        // Before the page is up, so it isn't taken for someone else's: the page starts afresh only when the person changes.
        let host = try await DuoHost(Self.page(try Self.sam(), draft: draft), as: .outer)
        defer { host.close() }
        draft.choosingPhoto = true
        try await waitFor { host.controller.presentedViewController != nil }
        let picker = try XCTUnwrap(host.controller.presentedViewController)
        for state: DuoState in [.innerLandscape(), .outer, .innerLandscape(foldActive: true)] {
            try await host.set(state)
            XCTAssertTrue(host.controller.presentedViewController === picker, "the picker is still up in \(state)")
        }
        draft.choosingPhoto = false
        try await waitFor { host.controller.presentedViewController == nil }
    }

    /// A fold doesn't do the page's loading again: `?connect=chatbot` opens its sheet once, and a fold that swaps the
    /// page's one column for its two panes doesn't open it again.
    func testBandChangeDoesNotReload() async throws {
        let d = try Self.sam()
        d.availability.heard(ai: AiStatus(byok: true))
        d.open(AppRoute(.profile, query: ["connect": "chatbot"]))
        let host = try await DuoHost(Self.page(d, query: ["connect": "chatbot"]), as: .outer)
        defer { host.close() }
        try await waitFor { host.controller.presentedViewController != nil }
        host.controller.dismiss(animated: false)
        try await waitFor { host.controller.presentedViewController == nil }
        for state: DuoState in [.innerLandscape(), .outer, .innerLandscape(foldActive: true)] {
            try await host.set(state)
            XCTAssertNil(host.controller.presentedViewController, "the link's sheet doesn't open again in \(state)")
        }
    }

    // MARK: Helpers

    /// The furthest down a scroll view goes, its bottom inset (the Duo's 34) included.
    static func end(of scroll: UIScrollView) -> CGFloat {
        max(0, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
    }

    /// Where the heading with this label is, in window points.
    private func frame(of heading: String, in host: DuoHost) async throws -> CGRect {
        let elements = try await host.elements()
        let found = try XCTUnwrap(elements.first { $0.accessibilityLabel == heading && $0.accessibilityTraits.contains(.header) },
                                  "\(heading) is a heading on the page")
        return found.accessibilityFrame
    }

    /// Taps the button with this identifier as VoiceOver would.
    private func tap(_ identifier: String, in host: DuoHost) async throws {
        let elements = try await host.elements()
        let button = try XCTUnwrap(elements.first { Self.identifier($0) == identifier }, "\(identifier) is on screen")
        XCTAssertTrue(button.accessibilityActivate(), identifier)
    }

    private func waitFor(_ condition: () -> Bool, seconds: Double = 5) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !condition() {
            if Date() > end { XCTFail("timed out"); return }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// An element's accessibility identifier: SwiftUI's elements answer it without saying they conform.
    static func identifier(_ element: NSObject) -> String? {
        if let id = (element as? UIAccessibilityIdentification)?.accessibilityIdentifier { return id }
        guard element.responds(to: NSSelectorFromString("accessibilityIdentifier")) else { return nil }
        return element.value(forKey: "accessibilityIdentifier") as? String
    }

    static func secureField(_ label: String, in view: UIView) -> UITextField? {
        if let field = view as? UITextField, field.isSecureTextEntry, field.accessibilityLabel == label { return field }
        for sub in view.subviews { if let field = secureField(label, in: sub) { return field } }
        return nil
    }
}

/// iOS 26's soft scroll edge at the top, left out of the drawings (see `ProfileDuoTests.page`).
private struct NoTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}
