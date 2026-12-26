import PhotosUI
import SwiftUI

/// The portrait studio (src/components/portraits/PortraitStudio.tsx), a sheet opened from Profile's photo: reference
/// photos of you, and likenesses made from them in the healthOS style on OpenAI, one at a time. A reference stays
/// private: only you can open it, and it goes to OpenAI only when you make a portrait from it. Nothing made here is used
/// until "Use this portrait", which cuts it out on this iPhone and saves it as your profile photo.
struct PortraitStudioSheet: View {
    let model: PortraitStudioModel
    let close: () -> Void
    /// Closes this and opens the OpenAI key's sheet.
    let connect: () -> Void
    @Environment(Dashboard.self) private var dashboard
    @State private var asking: PortraitAsk?
    @State private var askSource = false
    @State private var pickerShown = false
    @State private var picked: PhotosPickerItem?
    @State private var cameraShown = false

    var body: some View {
        SheetScaffold(title: PortraitWords.title, size: .lg, onClose: close) {
            PortraitStudioContent(
                model: model,
                byok: dashboard.availability.byok,
                ownKey: dashboard.availability.ai.value?.key("openai") != nil,
                connect: connect,
                add: { if UIImagePickerController.isSourceTypeAvailable(.camera) { askSource = true } else { pickerShown = true } },
                make: { ref in Task { await model.make(from: ref) } },
                use: { p in
                    if dashboard.status?.photo != nil { asking = PortraitAsk(picture: p, use: true) } else { Task { await model.use(p) } }
                },
                delete: { asking = PortraitAsk(picture: $0, use: false) })
        }
        .task { await dashboard.loadAI() }
        .task(id: model.making) { await model.poll() }
        .sensoryFeedback(.success, trigger: model.successes)
        .alert(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { ask in
            Button(ask.action, role: ask.use ? nil : .destructive) {
                Task { if ask.use { await model.use(ask.picture) } else { await model.delete(ask.picture) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: { ask in
            Text(ask.more(chosen: model.chosen))
        }
        .confirmationDialog("Add a photo", isPresented: $askSource) {
            Button("Choose a photo") { pickerShown = true }
            Button("Take a photo") { cameraShown = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $pickerShown, selection: $picked, matching: .images, photoLibrary: .shared())
        .onChange(of: picked) { _, item in
            guard let item else { return }
            picked = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { return model.notAnImage() }
                await model.add { PhotoPipeline.reference(data) }
            }
        }
        .fullScreenCover(isPresented: $cameraShown) {
            CameraPicker { image in
                cameraShown = false
                guard let image else { return }
                Task { await model.add { PhotoPipeline.reference(image) } }
            }
            .ignoresSafeArea()
        }
    }
}

/// What the studio shows for its model (no dashboard needed, so tests can draw it).
struct PortraitStudioContent: View {
    let model: PortraitStudioModel
    /// Keys can be stored on this server (nil: not known yet).
    let byok: Bool?
    /// The person connected their own OpenAI key.
    let ownKey: Bool
    var connect: () -> Void = {}
    var add: () -> Void = {}
    var make: (Portrait) -> Void = { _ in }
    var use: (Portrait) -> Void = { _ in }
    var delete: (Portrait) -> Void = { _ in }
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(PortraitWords.intro).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
            ProfileFine(PortraitWords.kept(canGenerate: model.canGenerate, ownKey: ownKey))
        }
        if model.list == nil {
            Loading(error: model.loadError, what: "your portrait photos") { Task { await model.read() } }
        } else {
            if !model.canGenerate {
                Notice(PortraitWords.keyNote(byok: byok), icon: "checkmark.shield") {
                    if byok == true { Button("Connect your OpenAI key", action: connect).buttonStyle(.btn(small: true)).accessibilityIdentifier("portraits.connect") }
                }
                .accessibilityIdentifier("portraits.keyNote")
            }
            ForEach(model.references) { ref in
                VStack(alignment: .leading, spacing: 12) {
                    source(ref)
                    said(ref.id)
                    tiles(model.made(from: ref))
                }
            }
            if !model.orphans.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    PanelHeading(PortraitWords.orphans)
                    tiles(model.orphans)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                if model.full {
                    Text(PortraitWords.full).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                } else {
                    Button(model.references.isEmpty ? "Add a photo" : "Add another photo", action: add)
                        .buttonStyle(.btn)
                        .disabled(model.busy)
                        .accessibilityIdentifier("portraits.add")
                    ProfileFine(PortraitWords.hint)
                }
                said("add")
            }
        }
    }

    /// How the last thing done about a picture is going, or went.
    @ViewBuilder private func said(_ about: String) -> some View {
        if model.at == about {
            if let step = model.step { ProfileSaid(step, quiet: true) } else { Problem(model.problem) }
        }
    }

    /// A photo of the person: when it was added, making a portrait from it, and deleting it.
    private func source(_ ref: Portrait) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                picture(ref, maxPixel: 240).frame(width: 54, height: 72).clipShape(shape).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    PanelHeading(PortraitWords.photoFrom(ref))
                    ProfileFine(PortraitWords.onlyYou)
                }
            }
            WrapLayout(spacing: 12, lineSpacing: 12) {
                Button(model.made(from: ref).contains { $0.status == "pending" } ? PortraitWords.making : PortraitWords.makeMine) { make(ref) }
                    .buttonStyle(.btn(small: true))
                    .disabled(!model.canMake)
                    .accessibilityIdentifier("portraits.make.\(ref.id)")
                Button("Delete") { delete(ref) }
                    .buttonStyle(.btnDanger(small: true))
                    .disabled(model.busy)
                    .accessibilityLabel(PortraitWords.deletePhotoLabel(ref))
                    .accessibilityIdentifier("portraits.delete.\(ref.id)")
            }
        }
    }

    @ViewBuilder private func tiles(_ portraits: [Portrait]) -> some View {
        if !portraits.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: tile), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 16) {
                ForEach(portraits) { p in
                    VStack(alignment: .leading, spacing: 8) {
                        portrait(p)
                        said(p.id)
                        WrapLayout(spacing: 8, lineSpacing: 12) {
                            if p.id == model.chosen {
                                Chip(PortraitWords.inUse)
                            } else if p.status == "ready" {
                                Button(PortraitWords.useThis) { use(p) }
                                    .buttonStyle(.btn(small: true))
                                    .disabled(model.busy)
                                    .accessibilityIdentifier("portraits.use.\(p.id)")
                            }
                            Button("Delete") { delete(p) }
                                .buttonStyle(.btnDanger(small: true))
                                .disabled(model.busy)
                                .accessibilityLabel(PortraitWords.deletePortraitLabel(p))
                                .accessibilityIdentifier("portraits.deletePortrait.\(p.id)")
                        }
                    }
                }
            }
        }
    }

    /// The 2:3 picture: the portrait, or that it's being made, or why it couldn't be.
    private func portrait(_ p: Portrait) -> some View {
        Color.clear
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay {
                switch p.status {
                case "ready":
                    picture(p, maxPixel: 600).accessibilityElement().accessibilityLabel(PortraitWords.portraitFrom(p)).accessibilityAddTraits(.isImage)
                case "pending":
                    words(PortraitWords.pending, Palette.muted)
                default:
                    words(PortraitWords.failure(p), Palette.error)
                }
            }
            .background(Palette.hover)
            .clipShape(shape)
    }

    private func words(_ text: String, _ color: Color) -> some View {
        Text(text).font(.app(.small)).foregroundStyle(color).multilineTextAlignment(.center).minimumScaleFactor(0.6).padding(12)
    }

    private func picture(_ p: Portrait, maxPixel: Int) -> some View {
        Palette.hover
            .overlay { if let image = model.thumbs[p.id] { Image(uiImage: image).resizable().scaledToFill() } }
            .task(id: p.status) { await model.loadThumbnail(p, maxPixel: maxPixel) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Radius.control, style: .continuous) }
}
