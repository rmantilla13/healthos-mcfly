import SwiftUI

// The frame of the way in (src/components/WelcomeShell.tsx, src/styles/onboarding.css): sign-in, an invite's "Create
// your account", a reset link's new password and the first-run steps share it, so joining reads as one flow. The
// healthOS mark top left, one button top right (Change server, Sign out, Close). Full screen: no tab bar and no
// navigation bar, except on a page pushed under More, which keeps its Back.
//
// On iPhone Duo: the outer display is the phone's layout. Opened in landscape the whole column keeps to the leading side
// of the fold, so no field or button is ever on it. The frame is one DuoPage and one DuoScroll whatever the band, so a
// fold never rebuilds a form: what's typed, the focus and the place on the page all stay.

enum WelcomeLook {
    /// The sign-in pages' widest (.sign-in), and the first-run steps' (.first-run).
    static let narrowCard: CGFloat = 440
    static let card: CGFloat = 1000
    /// The frame's top, where `scrollTop` goes back to.
    static let top = "welcome-top"
}

/// The frame itself: the mark and "healthOS", `end` at the top right, the content.
struct WelcomeFrame<End: View, Content: View>: View {
    /// Space above the card: a short form sits lower than the welcome's steps (.onb-body on a phone).
    var spacing: CGFloat = 24
    /// Each change goes back to the frame's top (a new step starts there, as the web scrolls to the top).
    var scrollTop = 0
    @ViewBuilder var end: End
    @ViewBuilder var content: Content

    init(spacing: CGFloat = 24, scrollTop: Int = 0, @ViewBuilder end: () -> End, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.scrollTop = scrollTop
        self.end = end()
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { scroll in
            frame.onChange(of: scrollTop) { _, _ in
                // Once the new content is laid out: in the same pass the scroll view still has the old one's height.
                Task { @MainActor in scroll.scrollTo(WelcomeLook.top, anchor: .top) }
            }
        }
    }

    private var frame: some View {
        // The page's margins are the Duo's (16 on every other iPhone, the system's beside a vertical bar), from the
        // DuoScroll. In a split the page keeps to the leading side of the fold (its trailing margin grows to the fold,
        // less the clearance) and its band is that side's, compact; unchanged otherwise. Nothing here branches on the
        // band or the fold.
        DuoPage(side: .leadingOfFold) { _ in
            DuoScroll { column }
                .scrollDismissesKeyboard(.interactively)
        }
        .background(Palette.page.ignoresSafeArea())
        .modifier(WelcomeBars(hidden: !pushed))
        .font(.app(.text))
        .tint(Palette.accent)
    }

    private var column: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    BrandMark().frame(width: 30, height: 30)
                    Text("healthOS")
                        .font(.app(.title))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                end
            }
            // As tall with a link as without, so the mark never moves between pages.
            .frame(minHeight: 44)
            // The mark and the link stop growing at xxLarge, so "healthOS" is never cut short; VoiceOver reads both.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .id(WelcomeLook.top)
            content.padding(.top, spacing)
        }
        .padding(.top, 16)
        .padding(.bottom, 24)
    }

    /// Shown as a page pushed over another (signed out, a page opened from More asks for sign-in): its Back and the
    /// tab bar stay, so there's a way back. A tab's own page, or the welcome over the app, isn't.
    @Environment(\.isPresented) private var pushed
}

/// The web shows the way in on its own, outside the dashboard: no bars over or under it. Only where the frame is a
/// tab's own page: pushed under More, hiding them would leave no Back, no tab bar and no swipe back.
private struct WelcomeBars: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        if hidden {
            content
                .toolbar(.hidden, for: .navigationBar)
                .toolbar(.hidden, for: .tabBar)
        } else {
            content
        }
    }
}

extension WelcomeFrame where End == EmptyView {
    init(spacing: CGFloat = 24, scrollTop: Int = 0, @ViewBuilder content: () -> Content) {
        self.init(spacing: spacing, scrollTop: scrollTop, end: { EmptyView() }, content: content)
    }
}

/// One form in the frame (.sign-in): a panel, its parts 18pt apart.
struct WelcomeCard<Content: View>: View {
    var narrow = true
    @ViewBuilder var content: Content

    init(narrow: Bool = true, @ViewBuilder content: () -> Content) {
        self.narrow = narrow
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content }
            .card()
            // No iPhone is as wide as these, so only the open Duo upright shows it.
            .frame(maxWidth: narrow ? WelcomeLook.narrowCard : WelcomeLook.card)
    }
}

/// A card's title and lede. The title is the page's heading.
struct WelcomeHead: View {
    let title: String
    var lede: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.app(.reading, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let lede {
                Text(lede).font(.app(.text)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A labelled field (Field in src/ui/ui.tsx): the label over its box, and an optional line under it.
struct WelcomeField<Focus: Hashable, Below: View>: View {
    let label: String
    @Binding var text: String
    var secure = false
    var readOnly = false
    var focus: FocusState<Focus?>.Binding
    let field: Focus
    var invalid = false
    /// The text field's own accessibility identifier (for UI tests), not the label's or the hint's.
    var id: String
    @ViewBuilder var below: Below

    init(_ label: String, text: Binding<String>, secure: Bool = false, readOnly: Bool = false, focus: FocusState<Focus?>.Binding, field: Focus,
         invalid: Bool = false, id: String, @ViewBuilder below: () -> Below) {
        self.label = label
        _text = text
        self.secure = secure
        self.readOnly = readOnly
        self.focus = focus
        self.field = field
        self.invalid = invalid
        self.id = id
        self.below = below()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The label over the field is hidden from VoiceOver: the field says it.
            Text(label).font(.app(.text, weight: .medium)).foregroundStyle(Palette.ink).accessibilityHidden(true)
            Group {
                if secure {
                    SecureField(label, text: $text, prompt: Text(""))
                } else {
                    TextField(label, text: $text, prompt: Text(""))
                }
            }
            .focused(focus, equals: field)
            .disabled(readOnly)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
            .inputBox(problem: invalid)
            .opacity(readOnly ? 0.7 : 1)
            // The web's focus ring (:focus-visible): 2pt of the accent just outside the field.
            .overlay {
                if focus.wrappedValue == field, !readOnly {
                    RoundedRectangle(cornerRadius: Radius.control + 3, style: .continuous).strokeBorder(Palette.accent, lineWidth: 2).padding(-3)
                }
            }
            below
        }
    }
}

extension WelcomeField where Below == EmptyView {
    init(_ label: String, text: Binding<String>, secure: Bool = false, readOnly: Bool = false, focus: FocusState<Focus?>.Binding, field: Focus,
         invalid: Bool = false, id: String) {
        self.init(label, text: text, secure: secure, readOnly: readOnly, focus: focus, field: field, invalid: invalid, id: id) { EmptyView() }
    }
}

/// A form's last row (.line): the main button, then what else there is beside it, wrapping under it when it doesn't fit.
struct WelcomeFoot<Start: View, Main: View>: View {
    @ViewBuilder var start: Start
    @ViewBuilder var main: Main

    init(@ViewBuilder start: () -> Start, @ViewBuilder main: () -> Main) {
        self.start = start()
        self.main = main()
    }

    var body: some View {
        WrapLayout(spacing: 12, lineSpacing: 8) {
            main
            start
        }
    }
}

extension WelcomeFoot where Start == EmptyView {
    init(@ViewBuilder main: () -> Main) { self.init(start: { EmptyView() }, main: main) }
}
