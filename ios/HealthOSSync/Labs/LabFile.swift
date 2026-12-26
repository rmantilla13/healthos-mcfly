import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A lab report ready to keep (src/labsUpload.ts): a PDF goes as it is; a photo is turned upright and made smaller until
/// it fits, which also drops where it was taken. Held in memory only, and sent as its own bytes.
struct LabFile: Equatable {
    let data: Data
    let mime: String
    let name: String

    /// The server's limit (server/labs.ts MAX_REPORT_BYTES).
    static let most = 4 * 1024 * 1024
    /// Pictures up to this go untouched: encoding a small screenshot again only blurs its words.
    static let asIs = 1_572_864
    static let edges = [2400, 2000, 1600]
    static let photoName = "Lab report.jpg"

    static let pdfTooLarge = "This PDF is over 4 MB, the most that can be kept. Try a photo or screenshot of the results pages instead."
    static let notAReport = "Choose a PDF, or a photo or screenshot of the report."
    static let cantOpen = "Couldn't open that image. Try a screenshot of the report instead."
    static let photoTooLarge = "That photo is too large to send, even made smaller. Try a screenshot of just the results."

    static func prepare(_ data: Data, name given: String) throws -> LabFile {
        let name = LabCollection.trimmed(given).isEmpty ? "Lab report" : LabCollection.trimmed(given)
        if data.starts(with: Data("%PDF".utf8)) || name.lowercased().hasSuffix(".pdf") {
            guard data.count <= most else { throw LabCollection.Wrong(pdfTooLarge) }
            return LabFile(data: data, mime: "application/pdf", name: name)
        }
        let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        guard let source, let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), CGImageSourceGetCount(source) > 0 else {
            let image = UTType(filenameExtension: (name as NSString).pathExtension)?.conforms(to: .image) == true
            throw LabCollection.Wrong(image ? cantOpen : notAReport)
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        if [.jpeg, .png, .webP].contains(type), data.count <= asIs, properties?[kCGImagePropertyGPSDictionary] == nil, let mime = type.preferredMIMEType {
            return LabFile(data: data, mime: mime, name: name)
        }
        return try fitted(name) { PhotoPipeline.prepare(data, longEdge: $0, quality: $1) }
    }

    /// The camera's photo.
    static func prepare(_ image: UIImage) throws -> LabFile { try fitted(photoName) { PhotoPipeline.prepare(image, longEdge: $0, quality: $1) } }

    private static func fitted(_ name: String, _ make: (Int, CGFloat) -> PreparedPhoto?) throws -> LabFile {
        for edge in edges {
            for quality in [0.9, 0.8, 0.7] {
                guard let photo = make(edge, quality) else { throw LabCollection.Wrong(cantOpen) }
                if photo.jpeg.count <= most { return LabFile(data: photo.jpeg, mime: "image/jpeg", name: jpegName(name)) }
            }
        }
        throw LabCollection.Wrong(photoTooLarge)
    }

    /// The name of a picture made a JPEG here: it opens as what it now is.
    static func jpegName(_ name: String) -> String {
        let end = (name as NSString).pathExtension.lowercased()
        if ["jpg", "jpeg"].contains(end) { return name }
        return (["heic", "heif", "png", "webp", "gif"].contains(end) ? (name as NSString).deletingPathExtension : name) + ".jpg"
    }

    /// What's said when it doesn't get there, or a reply has none of the server's own words.
    static func said(_ error: Error) -> String {
        switch error as? APIError {
        case .server(413, ""): "That file is too large to send. Try a smaller photo or a screenshot."
        case .server(_, let message): message.isEmpty ? "Something went wrong. Try again in a moment." : message
        case .network: "Couldn't reach healthOS. Check your connection and try again."
        default: error.localizedDescription
        }
    }
}
