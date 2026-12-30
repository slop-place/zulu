import QuickLookThumbnailing
import UIKit
import UniformTypeIdentifiers
import ZuluShare

/// A shared file, copied to where this process can read it for as long as it runs.
struct SharedFile {
    let url: URL
    let contentType: UTType
}

/// What another app handed over, split into the words and the files.
@MainActor
struct SharedContent {
    private static let unnamedFile = "file"
    private static let unnamedPicture = "image.png"

    let files: [NSItemProvider]
    private let words: [String]
    private let textProviders: [NSItemProvider]
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init(_ items: [NSExtensionItem]) {
        let providers = items.flatMap { $0.attachments ?? [] }
        files = providers.filter(Self.isFile)
        textProviders = providers.filter { !Self.isFile($0) }
        words = items.compactMap(\.attributedContentText?.string)
    }

    func draft() async -> String {
        var parts = words
        for provider in textProviders {
            if let text = await Self.text(from: provider) { parts.append(text) }
        }
        return SharedText.draft(from: parts)
    }

    /// An SVG and a contact card are text as well, and a text file has a file address where
    /// words selected in a page do not.
    private static func isFile(_ provider: NSItemProvider) -> Bool {
        let conforms = { (type: UTType) in provider.hasItemConformingToTypeIdentifier(type.identifier) }
        return [.image, .movie, .fileURL, .vCard].contains(where: conforms) || ![.url, .text].contains(where: conforms)
    }

    private static func text(from provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: URL.self) {
            return await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url?.absoluteString)
                }
            }
        }
        guard provider.canLoadObject(ofClass: String.self) else { return nil }
        return await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { text, _ in continuation.resume(returning: text) }
        }
    }

    // MARK: files

    static func contentType(of provider: NSItemProvider) -> UTType {
        let types = provider.registeredContentTypes
        return types.first { $0.conforms(to: .image) || $0.conforms(to: .movie) }
            ?? types.first { $0.conforms(to: .data) && !$0.conforms(to: .url) }
            ?? .data
    }

    static func name(of provider: NSItemProvider) -> String {
        let name = provider.suggestedName ?? unnamedFile
        guard URL(filePath: name).pathExtension.isEmpty,
              let suffix = contentType(of: provider).preferredFilenameExtension
        else { return name }
        return "\(name).\(suffix)"
    }

    func file(from provider: NSItemProvider) async -> SharedFile? {
        let type = Self.contentType(of: provider)
        let copy: URL? = await withCheckedContinuation { [folder] continuation in
            _ = provider.loadFileRepresentation(for: type) { url, _, _ in
                // The file is gone once this returns.
                continuation.resume(returning: url.flatMap { try? Self.keep($0, in: folder) })
            }
        }
        if let copy, !type.conforms(to: .image) || Self.isPicture(copy) {
            return SharedFile(url: copy, contentType: UTType(filenameExtension: copy.pathExtension) ?? type)
        }
        return await picture(from: provider)
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// The screenshot editor hands over an image object rather than a file.
    private func picture(from provider: NSItemProvider) async -> SharedFile? {
        guard provider.canLoadObject(ofClass: UIImage.self) else { return nil }
        let data: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
                continuation.resume(returning: (image as? UIImage)?.pngData())
            }
        }
        guard let data, let url = try? Self.destination(named: Self.unnamedPicture, in: folder), (try? data.write(to: url)) != nil
        else { return nil }
        return SharedFile(url: url, contentType: .png)
    }

    nonisolated private static func isPicture(_ url: URL) -> Bool {
        CGImageSourceCreateWithURL(url as CFURL, nil).map { CGImageSourceGetCount($0) > 0 } ?? false
    }

    nonisolated private static func keep(_ url: URL, in folder: URL) throws -> URL {
        let kept = try destination(named: url.lastPathComponent, in: folder)
        try FileManager.default.copyItem(at: url, to: kept)
        return kept
    }

    /// A folder each, since photos from different albums can share a name.
    nonisolated private static func destination(named name: String, in folder: URL) throws -> URL {
        let folder = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: name)
    }

    /// Drawn by the system in its own process: decoding a large photo here can take more
    /// memory than an extension is allowed.
    static func thumbnail(of file: SharedFile, side: CGFloat, scale: CGFloat) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: file.url, size: CGSize(width: side, height: side), scale: scale,
            representationTypes: .thumbnail
        )
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
    }
}
