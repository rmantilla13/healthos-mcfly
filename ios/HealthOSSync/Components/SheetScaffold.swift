import SwiftUI

/// How wide a sheet's column may get (--wide of Sheet in src/ui/ui.tsx). Only a sheet wider than
/// that (the inner display's centred sheet) is capped; every iPhone's sheet is narrower.
enum SheetSize: Sendable {
    /// 460: one short question or form.
    case sm
    /// 620: the default.
    case md
    /// 880: long forms and lists.
    case lg

    /// The column's width at most, its padding included.
    var maxWidth: CGFloat {
        switch self {
        case .sm: 460
        case .md: 620
        case .lg: 880
        }
    }
}

/// What closing would lose, asked first: the question, what goes, and the button that goes on (Unsaved in src/ui/ui.tsx).
struct Unsaved: Equatable {
    let question: String
    let lost: String
    let action: String

    /// Something typed that differs from what was there.
    static let changes = Unsaved(question: "Discard your changes?", lost: "They haven't been saved.", action: "Discard")
    /// While a save is on its way.
    static let saving = Unsaved(question: "Close while it's saving?", lost: "It may still save, but you won't be told if something goes wrong.", action: "Close anyway")

    /// A sheet's own state: saving wins over changes.
    static func when(changed: Bool, saving: Bool) -> Unsaved? { saving ? .saving : changed ? .changes : nil }
}

/// A sheet laid out as the web's dialogs (Sheet in src/ui/ui.tsx): its title and a close button, which stay in place, and
/// under them the body and its buttons on the right, scrolling as one. It opens at full height. While there's something `unsaved` it asks before it
/// closes, and a swipe down doesn't close it.
///
/// On iOS 27.1 and later it always sits in a NavigationStack with its bar hidden (DuoSheetStack), so its structure never
/// changes on a fold and nothing typed in it is lost (§4, O5); before 27.1, where no fold or vertical bar can happen,
/// it's as it always was. Where the sheet has a vertical bar of its own (the iPhone Duo's outer display), that bar
/// shows and holds Close (`.cancellationAction`, at its top) in place of the round ×. The sheet is its own scope: its
/// band comes from its own width, and it reads its own bar edge from inside itself (Shell/Duo/DuoScope.swift). It never
/// splits on the fold: the system places the sheet. Its band, width, height and table window (`\.duoTableWindow`) are
/// set for the views inside it: read them in a view inside the scaffold, not in the struct that builds it.
///
///     .sheet(isPresented: $editing) {
///         SheetScaffold(title: "Choose what Home shows") {
///             …
///         } footer: {
///             Button("Done") { editing = false }.buttonStyle(.btnPrimary)
///         }
///     }
struct SheetScaffold<Content: View, Footer: View>: View {
    let title: String
    /// The column's widest (the web's Sheet width).
    var size: SheetSize
    var unsaved: Unsaved?
    /// What the close button does; dismissing the sheet when nil.
    var onClose: (() -> Void)?
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    let hasFooter: Bool
    @State private var asking = false
    @Environment(\.dismiss) private var dismiss

    init(title: String, size: SheetSize = .md, unsaved: Unsaved? = nil, onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content,
         @ViewBuilder footer: () -> Footer) {
        self.unsaved = unsaved
        self.title = title
        self.size = size
        self.onClose = onClose
        self.content = content()
        self.footer = footer()
        hasFooter = Footer.self != EmptyView.self
    }

    var body: some View {
        DuoSheetStack {
            DuoScope(.sheet(maxWidth: size.maxWidth, padding: Self.padding)) { scope in
                // Close goes in the sheet's own bar only where there is one: a vertical bar, in the stack (27.1).
                let inBar = scope.barEdge != nil && DuoSheetStack<Content>.closesInBar
                VStack(spacing: 0) {
                    head(closeInBar: inBar, side: scope.margins.leading)
                    ScrollView { column(side: scope.margins.leading) }
                        .scrollDismissesKeyboard(.interactively)
                }
                    .font(.app(.text))
                    .foregroundStyle(Palette.ink)
                    .tint(Palette.accent)
                    .toggleStyle(.appSwitch)
                    .toolbar(inBar ? .visible : .hidden, for: .navigationBar)
                    .toolbar {
                        if inBar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(action: close) { Label("Close", systemImage: "xmark") }
                            }
                        }
                    }
            }
            // A keyboardDismissal() on this sheet's view asks for the keyboard's Done; inside the stack (27.1) the
            // sheet puts it here, where its fields can reach it (Shell/Duo/DuoKeyboard.swift).
            .duoSheetKeyboardDone()
        }
        .presentationDetents([.large])
        .presentationCornerRadius(Radius.panel)
        .presentationBackground(Palette.surface)
        .interactiveDismissDisabled(unsaved != nil)
        // Gone with what it asked about: a save that lands while it's up closes the question too.
        .alert((unsaved ?? .changes).question, isPresented: Binding(get: { asking && unsaved != nil }, set: { asking = $0 })) {
            Button((unsaved ?? .changes).action, role: .destructive, action: leave)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text((unsaved ?? .changes).lost)
        }
    }

    /// The sides' padding, as the web's phone sheet (--pad).
    static var padding: CGFloat { Space.pad }

    private func close() {
        if unsaved != nil { asking = true } else { leave() }
    }

    private func leave() {
        if let onClose { onClose() } else { dismiss() }
    }

    /// The title and Close, which stay put while the rest scrolls (.sheet-head in src/ui/ui.css).
    private func head(closeInBar: Bool, side: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 12) {
            PanelTitle(title)
            Spacer(minLength: 0)
            // Its picture lines up with the sheet's edge, not its 44 points.
            if !closeInBar { IconButton("xmark", "Close", action: close).padding(.trailing, -12) }
        }
        .padding(.horizontal, side)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    /// The sheet's column, `side` in from each edge: 16 on every iPhone; more on a sheet wider than its SheetSize.
    private func column(side: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
            if hasFooter {
                VStack(spacing: 16) {
                    Hairline().padding(.horizontal, -side)
                    HStack(spacing: 10) {
                        Spacer(minLength: 0)
                        footer
                    }
                }
            }
        }
        .padding(.horizontal, side)
        .padding(.top, 10)
        .padding(.bottom, 20)
    }
}

extension SheetScaffold where Footer == EmptyView {
    init(title: String, size: SheetSize = .md, unsaved: Unsaved? = nil, onClose: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, size: size, unsaved: unsaved, onClose: onClose, content: content) { EmptyView() }
    }
}
