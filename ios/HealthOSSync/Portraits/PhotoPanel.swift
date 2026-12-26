import PhotosUI
import SwiftUI

/// Profile's "Your photo" (src/components/portraits/PhotoPanel.tsx): the picture in the menu and on the Family board. A
/// photo from the library is cut out here on the iPhone with Apple Vision (PhotoCutout), shown before it's saved, then
/// uploaded. The portrait studio opens from here too, for a picture made from a photo.
struct PhotoPanel: View {
    let draft: ProfileDraft
    /// The page's sheet: the studio.
    let open: (ProfileSheet) -> Void
    @Environment(Dashboard.self) private var dashboard

    var body: some View {
        if let photo = draft.photo {
            Panel("Your photo") {
                PhotoNow(model: photo, photo: dashboard.status?.photo, name: dashboard.status?.settings?.name,
                         choose: { draft.choosingPhoto = true }, remove: { draft.askingRemove = true })
                if !draft.portraits.missing {
                    PanelRow(PortraitWords.title, note: Self.count(draft.portraits.list), icon: "photo") { open(.portraits) }
                        .accessibilityIdentifier("openPortraits")
                }
            }
        }
    }

    static func count(_ list: PortraitList?) -> String {
        guard let n = list?.portraits.count, n > 0 else { return "Make a portrait from a photo of you" }
        return "\(n) \(n == 1 ? "picture" : "pictures")"
    }
}

/// The photo there is, or how a new one came out before it's saved, with what can be done (no dashboard needed, so tests
/// can draw it).
struct PhotoNow: View {
    let model: PhotoAsIsModel
    let photo: PhotoMeta?
    let name: String?
    let choose: () -> Void
    let remove: () -> Void

    var body: some View {
        let cut = model.preview
        HStack(spacing: 14) {
            if let cut {
                Image(uiImage: UIImage(cgImage: cut.avatar)).resizable().scaledToFill().frame(width: 72, height: 72).clipShape(Circle())
                    .accessibilityLabel(PhotoWords.new)
            } else {
                Avatar(photo: photo, name: name, size: 72)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(cut == nil ? PhotoWords.line : PhotoWords.previewLine).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                if photo != nil, cut == nil {
                    Button(PhotoWords.remove, action: remove)
                        .buttonStyle(.btnDanger(small: true))
                        .disabled(model.busy)
                        .accessibilityIdentifier("photo.remove")
                }
            }
        }
        if cut != nil {
            WrapLayout(spacing: 12, lineSpacing: 8) {
                Button(PhotoWords.save) { Task { await model.save() } }.buttonStyle(.btnPrimary).accessibilityIdentifier("photo.save")
                Button(PhotoWords.cancel) { model.cancel() }.buttonStyle(.btn)
            }
            .disabled(model.busy)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Button(photo == nil ? PhotoWords.choose : PhotoWords.chooseAgain, action: choose)
                    .buttonStyle(.btn)
                    .disabled(model.busy)
                    .accessibilityIdentifier("photo.choose")
                ProfileFine(PhotoWords.hint)
            }
        }
        if let error = model.error { Problem(error) } else { ProfileSaid(model.said, quiet: true) }
    }
}

enum PhotoWords {
    /// The web adds that it can be the figure in the iPhone app: Home shows only the 3D body now, so not here.
    static let line = "Your picture in the menu and on the Family board."
    static let previewLine = "This is how it came out. Save it to use it."
    /// The web's hosted line: on the iPhone the photo is always cut out on the device, whatever the server.
    static let hint = "It's cut out on this device. Only the cut-out, a small picture of your face and the points for your readings are saved."
    static let choose = "Choose a photo"
    static let chooseAgain = "Choose a new photo"
    static let save = "Save photo"
    static let cancel = "Cancel"
    static let remove = "Remove photo"
    static let new = "Your new photo"
    static let cutting = "Cutting out your photo…"
    static let saving = "Saving…"
    static let saved = "Photo saved."
    static let removed = "Photo removed."
    static let askRemove = "Remove your photo?"
    static let askRemoveMore = "Your initial shows instead, in the menu and on the Family board. It can't be undone, but you can add a photo again."
    // src/portraits.ts postPhoto.
    static let tooLarge = "That photo came out too large to save. Try another one."
    static let couldNotSave = "Couldn't save the photo. Try again in a moment."
    /// A server older than photos from the app (its catch-all 404 for the upload).
    static let notHere = "This server can't take photos from the app yet. Update healthOS, or use the website."
    // src/photo/process.ts, where the iPhone's cut-out (PhotoCutout) words the same failure its own way.
    static let noFace = "No face found. Use a photo where your face is clearly visible."
    static let unreadable = "Couldn't read that image. Use a JPEG or PNG photo."

    /// Cutting out failed: in the web's words where they differ from the cut-out's own.
    static func cutOutFailure(_ error: Error) -> String {
        let said = error.localizedDescription
        if said.hasPrefix("No face found") { return noFace }
        if said.hasPrefix("Couldn't read that image") { return unreadable }
        return said
    }

    /// Saving failed: too large (here or at the server), a server without the route, unreachable, or the server's words.
    static func saveFailure(_ error: Error) -> String {
        switch error {
        case let failure as PhotoCutout.Failure: return failure.message.contains("too large") ? tooLarge : failure.message
        case APIError.server(413, _): return tooLarge
        case let api as APIError where api.routeMissing: return notHere
        case APIError.server(_, let said): return said.isEmpty ? couldNotSave : said
        case APIError.network: return PortraitWords.unreachable
        default: return error.localizedDescription
        }
    }
}

extension APIClient {
    /// Removes the profile photo (POST /api/profile/photo/clear); the answer is the status, now without one. Home, Body,
    /// the avatar and the Family board go back to no photo.
    func clearPhoto() async throws -> ServerStatus {
        try await sendJSON("POST", "/profile/photo/clear", [:])
    }
}

/// What the photo panel asks the server and the phone for, so a test can stand in for each (`live` is the app's).
struct PhotoAsIsService {
    /// The person it's for is still the one signed in, on the same server; a CancellationError otherwise.
    var still: @MainActor () throws -> Void
    /// The on-device cut-out (PhotoCutout, Apple Vision), off the main thread.
    var cutOut: @MainActor (Data) async throws -> PhotoCutout
    /// POST /api/profile/photo/upload.
    var upload: @MainActor (PhotoCutout) async throws -> Void
    /// POST /api/profile/photo/clear: the status, now without a photo.
    var clear: @MainActor () async throws -> ServerStatus
    /// Shows a status the server answered with (`Dashboard.showChanged`).
    var showChanged: @MainActor (ServerStatus) -> Void
    /// Forgets the photo's copies kept on this phone (ProfileImages).
    var forgetImages: @MainActor () -> Void
    /// The photo changed: read the dashboard again, as the web's notifyDataChanged.
    var reload: @MainActor () async -> Void

    /// The app's, for `person`: nothing goes out, and no answer is shown, once they've signed out or someone else has
    /// signed in.
    @MainActor static func live(_ dashboard: Dashboard, for person: String) -> PhotoAsIsService {
        PhotoAsIsService(
            still: { try SignedInPerson.check(dashboard, is: person) },
            cutOut: { data in try await Task.detached(priority: .userInitiated) { try PhotoCutout.process(data) }.value },
            upload: { photo in try await dashboard.uploadPhoto(photo, for: person) },
            clear: { try await dashboard.fetch { try await $0.clearPhoto() } },
            showChanged: { dashboard.showChanged($0) },
            forgetImages: { ProfileImages.clear() },
            reload: { if (try? SignedInPerson.check(dashboard, is: person)) != nil { await dashboard.load() } })
    }
}

extension Dashboard {
    /// Uploads a cut-out as the profile photo, only while `person` is still the one signed in (it stops quietly
    /// otherwise); a 401 drops to sign-in, as every request does.
    func uploadPhoto(_ photo: PhotoCutout, for person: String?) async throws {
        try SignedInPerson.check(self, is: person)
        try await fetch { try await $0.uploadPhoto(photo) }
    }
}

/// The photo panel's state and steps: cutting a photo out, the preview, saving it and removing the one there is. What it
/// holds is one person's, in memory only.
@MainActor
@Observable
final class PhotoAsIsModel {
    /// Cutting out, saving or removing.
    private(set) var busy = false
    /// What it's doing, then what it did.
    private(set) var said = ""
    /// How the cut-out came out, before it's saved.
    private(set) var preview: PhotoCutout?
    /// What went wrong, in the web's words.
    private(set) var error: String?
    let service: PhotoAsIsService

    init(service: PhotoAsIsService) { self.service = service }

    private func run(_ words: (Error) -> String, _ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        do {
            try await work()
        } catch {
            said = ""
            if !APIClient.isCancellation(error) { self.error = words(error) }
        }
        busy = false
    }

    /// Cuts out a chosen photo here, for the preview. `load` reads the photo from the picker (nil: it isn't an image).
    func process(_ load: () async throws -> Data?) async {
        await run(PhotoWords.cutOutFailure) {
            said = PhotoWords.cutting
            guard let data = try await load() else { throw PhotoCutout.Failure(message: PortraitWords.notAnImage) }
            preview = try await service.cutOut(data)
            said = ""
        }
    }

    /// Save photo: the preview becomes the profile photo, and the dashboard is read again.
    func save() async {
        guard let preview else { return }
        await run(PhotoWords.saveFailure) {
            said = PhotoWords.saving
            try await service.upload(preview)
            self.preview = nil
            said = PhotoWords.saved
            await service.reload()
        }
    }

    /// Cancel: the preview goes, nothing saved.
    func cancel() { preview = nil }

    /// Remove photo: it goes from the menu and the Family board, and the copies kept on this phone go with it. Only for the
    /// person it was opened for, and their answer is shown only while they're still signed in.
    func remove() async {
        await run(PortraitWords.message) {
            try service.still()
            let status = try await service.clear()
            try service.still()
            service.showChanged(status)
            service.forgetImages()
            said = PhotoWords.removed
        }
    }
}
