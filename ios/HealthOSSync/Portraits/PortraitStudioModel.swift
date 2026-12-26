import ImageIO
import Observation
import UIKit

// The portrait studio's state and steps (src/components/portraits/PortraitStudio.tsx, src/portraits.ts): the list of
// reference photos and the portraits made from them, what's being done right now, and "Use this portrait". Images are
// fetched into memory and shrunk to thumbnails there; the full image is fetched again for Use and let go after. Nothing
// here is written to disk, cached in ProfileImages or logged.

/// What the studio asks the server and the phone for, so a test can stand in for each (`live` is the app's).
struct PortraitService {
    var list: @MainActor () async throws -> PortraitList?
    var addReference: @MainActor (PreparedPhoto) async throws -> Portrait
    var generate: @MainActor (_ referenceId: String) async throws -> Portrait
    var delete: @MainActor (_ id: String) async throws -> PortraitList
    var choose: @MainActor (_ id: String) async throws -> PortraitList
    var image: @MainActor (_ id: String) async throws -> Data
    /// The on-device cut-out (PhotoCutout, Apple Vision), off the main thread.
    var cutOut: @MainActor (Data) async throws -> PhotoCutout
    /// POST /api/profile/photo/upload.
    var upload: @MainActor (PhotoCutout) async throws -> Void
    /// The profile photo changed: read the dashboard again, as the web's notifyDataChanged.
    var photoChanged: @MainActor () async -> Void
    /// The wait between checks while a portrait is being made.
    var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// The app's, for the person signed in now. Each write first checks that same person is still signed in on the
    /// same server: one started for them (Use this portrait takes a few seconds) never goes out as whoever signs in
    /// next. Otherwise it stops with a CancellationError, which the studio stays quiet about.
    @MainActor static func live(_ dashboard: Dashboard) -> PortraitService {
        let who = dashboard.signedInPerson
        let still = { try SignedInPerson.check(dashboard, is: who) }
        return PortraitService(
            list: { try await dashboard.portraits() },
            addReference: { photo in try still(); return try await dashboard.addReference(photo) },
            generate: { id in try still(); return try await dashboard.generatePortrait(referenceId: id) },
            delete: { id in try still(); return try await dashboard.deletePortrait(id: id) },
            choose: { id in try still(); return try await dashboard.choosePortrait(id: id) },
            image: { try await dashboard.portraitImage(id: $0) },
            cutOut: { data in try await Task.detached(priority: .userInitiated) { try PhotoCutout.process(data) }.value },
            upload: { photo in try still(); try await dashboard.fetch { try await $0.uploadPhoto(photo) } },
            photoChanged: { if (try? still()) != nil { await dashboard.load() } })
    }
}

/// Who a card's reads and writes are for: the server and the account signed in there. What Profile holds
/// starts afresh when it changes, and a write started for one person checks it's still them first.
enum SignedInPerson {
    /// Stops (CancellationError) unless `person` is still the one signed in, on the same server.
    @MainActor static func check(_ dashboard: Dashboard, is person: String?) throws {
        guard let person, dashboard.signedInPerson == person else { throw CancellationError() }
    }
}

extension Dashboard {
    /// "<server>|<account id>" while someone's signed in (the account id is empty on a server without sign-in); nil
    /// otherwise.
    var signedInPerson: String? {
        guard phase == .ready else { return nil }
        return "\(Config.serverURL()?.absoluteString ?? "")|\(account?.id ?? status?.user?.id ?? "")"
    }
}

@MainActor
@Observable
final class PortraitStudioModel {
    /// How often the list is checked while a portrait is being made (POLL_MS).
    static let pollInterval: Duration = .milliseconds(3500)

    /// The list as last read; nil until the first read, or on a server without portraits (`missing`).
    private(set) var list: PortraitList?
    /// The server predates portraits (GET /api/portraits answered its catch-all 404).
    private(set) var missing = false
    /// The first read failed, in the server's words; a later failure keeps the list on screen.
    private(set) var loadError: String?
    /// What the last action was about ("add", or a picture's id), the step it's at while it's under way, and what went
    /// wrong with it: its words go beside that.
    private(set) var at = ""
    private(set) var step: String?
    private(set) var problem: String?
    /// Shrunk images by id, in memory only.
    private(set) var thumbs: [String: UIImage] = [:]
    /// Goes up with each photo added and each portrait put to use, for the success haptic.
    private(set) var successes = 0
    /// Set by the view once it has the dashboard.
    var service: PortraitService?
    /// Each read's number, so an older answer never replaces a newer one.
    private var reads = 0

    init(service: PortraitService? = nil) { self.service = service }

    // MARK: What's shown

    var portraits: [Portrait] { list?.portraits ?? [] }
    var references: [Portrait] { portraits.filter { $0.kind == "reference" } }
    var made: [Portrait] { portraits.filter { $0.kind == "generated" } }
    /// One is being made: one at a time, and the list is checked until it's done.
    var making: Bool { made.contains { $0.status == "pending" } }
    /// Portraits whose reference was deleted.
    var orphans: [Portrait] { made.filter { p in !references.contains { $0.id == p.referenceId } } }
    var canGenerate: Bool { list?.canGenerate ?? false }
    /// Five references: the most there can be.
    var full: Bool { references.count >= PortraitLimits.maxReferences }
    /// Something is under way: every other button waits.
    var busy: Bool { step != nil }
    var chosen: String? { list?.chosen }

    func made(from ref: Portrait) -> [Portrait] { made.filter { $0.referenceId == ref.id } }

    /// Make my portrait can be pressed: a key to make it with, none being made, nothing else under way.
    var canMake: Bool { canGenerate && !making && !busy }

    // MARK: Reading

    /// GET /api/portraits. The list shows as soon as it's read; a failure before any list says so, after one keeps it.
    func read() async {
        guard let service else { return }
        reads += 1
        let mine = reads
        do {
            let answer = try await service.list()
            guard mine == reads else { return }
            if let answer {
                apply(answer)
                missing = false
            } else {
                list = nil
                missing = true
            }
            loadError = nil
        } catch {
            guard mine == reads, !PortraitWords.cancelled(error) else { return }
            if list == nil { loadError = PortraitWords.message(error) }
        }
    }

    /// While a portrait is being made, the list is read every 3.5 s until the server says ready or failed. The view runs
    /// this while the studio is open, and it ends when nothing's pending or the studio goes.
    func poll() async {
        guard let service else { return }
        while making, !Task.isCancelled {
            do { try await service.sleep(Self.pollInterval) } catch { return }
            if Task.isCancelled { return }
            await read()
        }
    }

    private func apply(_ answer: PortraitList) {
        list = answer
        let ids = Set(answer.portraits.map(\.id))
        thumbs = thumbs.filter { ids.contains($0.key) }
    }

    /// A ready photo's image, shrunk to `maxPixel` on its long side, for its tile. Fetched once; one that's gone, or
    /// can't be read, stays without.
    func loadThumbnail(_ p: Portrait, maxPixel: Int) async {
        guard thumbs[p.id] == nil, p.status == "ready", let service else { return }
        guard let data = try? await service.image(p.id) else { return }
        let image = await Task.detached(priority: .utility) { PortraitImages.thumbnail(data, maxPixel: maxPixel) }.value
        guard let image, portraits.contains(where: { $0.id == p.id }) else { return }
        thumbs[p.id] = image
    }

    // MARK: Changes

    /// Does `work`, with its words beside `about`. Even a failure can leave something changed (the photo saved, but the
    /// portrait not marked as in use), so the list is read again either way.
    private func run(_ about: String, _ first: String, _ work: () async throws -> Void) async {
        guard !busy else { return }
        at = about
        step = first
        problem = nil
        do {
            try await work()
        } catch {
            if !PortraitWords.cancelled(error) { problem = PortraitWords.message(error) }
        }
        step = nil
        await read()
    }

    /// Adds a photo of the person: shrunk on the phone as the web does (PhotoPipeline.reference), then kept.
    func add(_ photo: @escaping @Sendable () -> PreparedPhoto?) async {
        guard let service else { return }
        await run("add", PortraitWords.adding) {
            guard let prepared = await Task.detached(priority: .userInitiated, operation: photo).value else {
                throw PortraitWords.Failure(PortraitWords.cantOpen)
            }
            _ = try await service.addReference(prepared)
            successes += 1
        }
    }

    /// A photo the picker couldn't hand over as an image.
    func notAnImage() {
        at = "add"
        problem = PortraitWords.notAnImage
    }

    /// Make my portrait: the server starts it and answers at once; the list then shows it being made.
    func make(from ref: Portrait) async {
        guard let service, canMake else { return }
        await run(ref.id, PortraitWords.starting) { _ = try await service.generate(ref.id) }
    }

    /// Deletes a photo or a portrait, after its question was answered.
    func delete(_ p: Portrait) async {
        guard let service else { return }
        await run(p.id, PortraitWords.deleting) { apply(try await service.delete(p.id)) }
    }

    /// Use this portrait, in the web's order: its image, the cut-out made here, saved as the profile photo, and marked as
    /// the one in use only then, so it's remembered with the photo it became.
    func use(_ p: Portrait) async {
        guard let service else { return }
        await run(p.id, PortraitWords.loadingPortrait) {
            let data: Data
            do { data = try await service.image(p.id) } catch {
                if PortraitWords.cancelled(error) { throw error }
                throw PortraitWords.Failure(PortraitWords.couldNotLoad)
            }
            step = PortraitWords.cuttingOut
            let cut: PhotoCutout
            do { cut = try await service.cutOut(data) } catch {
                if PortraitWords.cancelled(error) { throw error }
                throw PortraitWords.Failure(PortraitWords.cutOutFailure(error))
            }
            step = PortraitWords.saving
            do { try await service.upload(cut) } catch {
                if PortraitWords.cancelled(error) { throw error }
                throw PortraitWords.Failure(PhotoWords.saveFailure(error))
            }
            apply(try await service.choose(p.id))
            successes += 1
            await service.photoChanged()
        }
    }
}

/// Images from the server, shrunk in memory.
enum PortraitImages {
    /// The image at most `maxPixel` on its long side, decoded as it's shrunk (JPEG, PNG and WebP alike), its
    /// transparency kept. nil when the bytes aren't an image.
    static func thumbnail(_ data: Data, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}

/// The studio's words, as PortraitStudio.tsx and src/portraits.ts write them. PortraitsTests reads those files to keep them
/// in step.
enum PortraitWords {
    /// A failure whose message is already the words to show.
    struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static let title = "Your portrait photos"
    static let intro = "Add a photo of yourself, and healthOS makes a portrait from it. Nothing you make here is used until you choose it."
    static let connectKey = "Making a portrait needs your OpenAI key."
    static let hint = "A clear photo of just you, best from head to toe and facing the camera."
    static let full = "You have \(PortraitLimits.maxReferences) photos, the most there can be. Delete one to add another."
    static let notAnImage = "Choose an image file (JPEG or PNG)."
    static let cantOpen = "That photo couldn't be opened here. Try a JPEG or PNG."
    static let adding = "Adding your photo…"
    static let starting = "Starting…"
    static let deleting = "Deleting…"
    static let onlyYou = "Only you can see it"
    static let makeMine = "Make my portrait"
    static let making = "Making…"
    static let orphans = "From photos you've deleted"
    static let inUse = "In use"
    static let pending = "Making your portrait… This can take a minute."
    static let failedDefault = "This portrait couldn't be made. Try again."
    static let useThis = "Use this portrait"
    // src/portraits.ts makeProfilePhoto.
    static let loadingPortrait = "Loading your portrait…"
    static let saving = "Saving…"
    static let couldNotLoad = "Couldn't load this portrait. Check your connection and try again."
    static let noFace = "healthOS couldn't find a face in this portrait, so it can't be your photo. Try making another."
    static let unreachable = "Couldn't reach healthOS. Check your connection and try again."
    /// One of the cut-out's own steps (src/photo/process.ts), shown while the iPhone's runs in one go.
    static let cuttingOut = "Cutting you out…"
    /// src/lib.ts, for an answer without the server's words.
    static let somethingWrong = "Something went wrong. Try again in a moment."

    /// Where the photos are kept, and whose OpenAI account one goes to: the person's own key, or this server's.
    static func kept(canGenerate: Bool, ownKey: Bool) -> String {
        "Your photos are kept in your healthOS account, where only you can open them. One goes to OpenAI, on \(canGenerate && !ownKey ? "this healthOS server's key" : "your own key"), only when you make a portrait from it."
    }

    /// Why a portrait can't be made here: keys can't be stored on this server (byok false), or the person hasn't connected
    /// one. Unknown reads as the second, as the web's does while loading.
    static func keyNote(byok: Bool?) -> String { byok == false ? ServerWords.portraitNeedsKeyNotHere : connectKey }

    static func photoFrom(_ ref: Portrait) -> String { "Your photo from \(day(ref))" }
    static func deletePhotoLabel(_ ref: Portrait) -> String { "Delete your photo from \(day(ref))" }
    static func portraitFrom(_ p: Portrait) -> String { "Your portrait from \(day(p))" }
    static func deletePortraitLabel(_ p: Portrait) -> String { "Delete the portrait from \(day(p))" }

    /// A failed portrait's reason, the server's plain words, or the web's own when it gave none.
    static func failure(_ p: Portrait) -> String { p.error.flatMap { $0.isEmpty ? nil : $0 } ?? failedDefault }

    /// The day it was added where the phone is, written as every other day in the app.
    static func day(_ p: Portrait) -> String { p.createdAt.map { Fmt.day(Day.of(Date(timeIntervalSince1970: $0 / 1000))) } ?? "" }

    /// An error in the words the web shows (src/lib.ts): the server's own message whatever its code (a 404's "That
    /// photo is already gone.", a 429's day limit), its plain fallback when it sent none, and "Couldn't reach
    /// healthOS…" for a request that never got an answer; anything else as it describes itself.
    static func message(_ error: Error) -> String {
        switch error {
        case APIError.server(_, let said): said.isEmpty ? somethingWrong : said
        case APIError.network: unreachable
        default: error.localizedDescription
        }
    }

    /// The cut-out's failure on a portrait (src/portraits.ts): without a face it can't be the photo; any other in the words
    /// a photo's cut-out shows for it (src/photo/process.ts).
    static func cutOutFailure(_ error: Error) -> String {
        error.localizedDescription.hasPrefix("No face found") ? noFace : PhotoWords.cutOutFailure(error)
    }

    static func cancelled(_ error: Error) -> Bool { APIClient.isCancellation(error) }
}

/// What the studio asks first (its Confirm): using a portrait in place of the photo there is, or deleting one.
struct PortraitAsk: Identifiable {
    let picture: Portrait
    let use: Bool
    var id: String { picture.id }

    private var reference: Bool { picture.kind == "reference" }
    var title: String { use ? "Use this portrait as your photo?" : reference ? "Delete this photo?" : "Delete this portrait?" }
    var action: String { use ? PortraitWords.useThis : reference ? "Delete photo" : "Delete portrait" }

    func more(chosen: String?) -> String {
        use ? "It replaces the photo you have now, which can't be brought back."
            : reference ? "It can't be undone. Portraits already made from it stay until you delete them."
            : picture.id == chosen ? "It can't be undone. Your profile photo made from it stays, and you can remove that in Profile."
            : "It can't be undone."
    }
}
