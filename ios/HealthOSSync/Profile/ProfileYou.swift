import SwiftUI

// Profile's You tab (src/pages/Profile.tsx): your figure, about you, and your photo (Portraits/PhotoPanel.swift).

/// How the person sees themselves: the 3D body or numbers only, and which body.
struct YourFigurePanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        let saver = draft.figure
        let bodyOn = saver.shown("perspective", settings.perspective) != Perspective.stats.rawValue
        let figure = saver.shown("figure", settings.figure).flatMap(FigureVariant.init(rawValue:)) ?? .of(settings)
        Panel("Your figure") {
            Group {
                if bodyOn {
                    BodyMap(variant: figure).frame(height: 320)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Signal.all.prefix(5)) { signal in
                            if signal.id != Signal.all[0].id { Hairline() }
                            PanelRow(signal.name)
                        }
                    }
                    .frame(minHeight: 320)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .background(Palette.hover, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            FigureChoices(bodyOn: bodyOn) { body in
                guard body != bodyOn else { return }
                save(body ? ["perspective": Perspective.portrait.rawValue, "figure": figure.rawValue] : ["perspective": Perspective.stats.rawValue])
            }
            if bodyOn {
                Segmented("Which body", value: Binding(get: { figure }, set: { if $0 != figure { save(["figure": $0.rawValue]) } }),
                          options: [.init(value: FigureVariant.woman, label: "Woman's body"), .init(value: .man, label: "Man's body")])
            }
            Problem(saver.error)
        }
    }

    private func save(_ fields: [String: Any]) { Task { await draft.figure.put(fields, dashboard) } }
}

/// Your name, and the three answers only you see.
struct AboutYouPanel: View {
    let settings: ServerStatus.Settings
    let draft: ProfileDraft
    @Environment(Dashboard.self) private var dashboard
    @FocusState private var ageFocused: Bool

    static let genders: [(value: String, label: String)] = Gender.allCases.map { ($0.rawValue, $0.label) }
    static let sexes: [(value: String, label: String)] = [("female", "Female"), ("male", "Male"), ("unspecified", "Prefer not to say")]
    static let leaves = "Saved. The comparison with people your age is off now: it needs an age of 18 or over."

    static func stored(_ s: ServerStatus.Settings) -> [String: String] {
        ["name": s.name ?? "", "age": s.age.map(String.init) ?? "", "gender": s.gender ?? "", "sex": s.sex ?? ""]
    }

    /// What Save sends for `now`; nil while the age can't be read. The age, gender and figure came together, so a server
    /// without them (`knowsAge` false) is sent only the rest.
    static func fields(_ now: [String: String], knowsAge: Bool) -> [String: Any]? {
        let typed = now["age"]!.trimmingCharacters(in: .whitespaces)
        let age = OnboardingFlow.parseAge(typed)
        if !typed.isEmpty, age == nil { return nil }
        func orNone(_ key: String) -> Any { now[key]!.isEmpty ? NSNull() : now[key]! }
        var fields: [String: Any] = ["name": now["name"]!.trimmingCharacters(in: .whitespacesAndNewlines), "sex": orNone("sex")]
        if knowsAge {
            fields["age"] = age.map { $0 as Any } ?? NSNull()
            fields["gender"] = orNone("gender")
        }
        return fields
    }

    var body: some View {
        let stored = Self.stored(settings)
        let now = stored.merging(draft.aboutTyped) { $1 }
        let knowsAge = settings.perspective != nil
        let fields = Self.fields(now, knowsAge: knowsAge)
        Panel("About you") {
            VStack(alignment: .leading, spacing: 16) {
                ProfileField("Name", hint: "Your family sees this, and nothing else here.") {
                    TextField("Name", text: text("name", now), prompt: Text(""))
                        .textContentType(.givenName)
                        .submitLabel(.done)
                        .inputBox()
                        .accessibilityIdentifier("profileName")
                }
                if knowsAge {
                    ProfileField("Age", hint: "Only for comparing with people your age.", error: fields == nil ? "Enter your age in whole years, from 1 to 120." : nil) {
                        TextField("Age", text: text("age", now), prompt: Text(""))
                            .keyboardType(.numberPad)
                            .focused($ageFocused)
                            .inputBox(problem: fields == nil)
                            .duoFieldDone(ageFocused)
                            .accessibilityIdentifier("profileAge")
                    }
                    ProfileField("How do you describe yourself?", hint: "Only for the body you see, until you pick one.") {
                        ProfilePick(label: "How do you describe yourself?", value: text("gender", now), options: Self.genders)
                            .accessibilityIdentifier("profileGender")
                    }
                }
                ProfileField("Sex, for blood results", hint: "Some have a different typical range for women and men.") {
                    ProfilePick(label: "Sex, for blood results", value: text("sex", now), options: Self.sexes)
                        .accessibilityIdentifier("profileSex")
                }
                ProfileSave(ready: fields != nil && now != stored, busy: draft.about.busy, done: draft.aboutDone, error: draft.about.error, id: "saveAbout") {
                    if let fields { Task { await save(fields, now) } }
                }
            }
        }
    }

    private func text(_ key: String, _ now: [String: String]) -> Binding<String> {
        Binding(get: { now[key]! }, set: { typed in
            guard typed != now[key] else { return }
            draft.aboutTyped[key] = String(typed.prefix(key == "name" ? 40 : key == "age" ? 3 : 100))
            draft.aboutDone = ""
        })
    }

    private func save(_ fields: [String: Any], _ now: [String: String]) async {
        hideKeyboard()
        // The server turns the comparison off by itself for someone without an adult age.
        let leaves = settings.peerComparison == true && !OnboardingFlow.canJoinPeers(OnboardingFlow.parseAge(now["age"]!))
        guard await draft.about.put(fields, dashboard) else { return }
        draft.aboutTyped = [:]
        draft.aboutDone = leaves ? Self.leaves : "Saved."
    }
}
