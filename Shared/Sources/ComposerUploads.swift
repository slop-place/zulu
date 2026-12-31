import SwiftUI
import UniformTypeIdentifiers
import ZuluCompose
import ZuluMarkup

/// The files attached to the composer's draft, and the uploads carrying them to the realm.
@MainActor
@Observable
final class ComposerUploads {
    typealias Loader = @Sendable () async -> Data?

    private static let imageMIMEPrefix = "image/"
    private static let unreadable = "The file could not be read."

    /// Where an upload's bytes come from, kept so a failed upload can be tried again.
    private struct Source {
        let filename: String
        let contentType: String
        let load: Loader
    }

    private(set) var pending = PendingUploads()
    private(set) var previews: [UUID: Image] = [:]
    @ObservationIgnored private var sources: [UUID: Source] = [:]
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    func upload(_ data: Data, filename: String, contentType: String, model: AppModel) {
        upload(filename: filename, contentType: contentType, model: model) { data }
    }

    /// The card shows at once; `load` runs inside the upload, so a slow read, like a photo
    /// coming down from iCloud, shows as an upload that has not started yet.
    func upload(filename: String, contentType: String, model: AppModel, load: @escaping Loader) {
        let id = pending.add(filename: filename, isImage: contentType.hasPrefix(Self.imageMIMEPrefix))
        sources[id] = Source(filename: filename, contentType: contentType, load: load)
        start(id, model: model)
    }

    func upload(files urls: [URL], model: AppModel) {
        for url in urls where url.isFileURL {
            let type = UTType(filenameExtension: url.pathExtension) ?? .data
            upload(filename: url.lastPathComponent, contentType: type.preferredMIME, model: model) {
                await Self.contents(of: url)
            }
        }
    }

    @concurrent
    nonisolated private static func contents(of url: URL) async -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try? Data(contentsOf: url)
    }

    func retry(_ id: UUID, model: AppModel) {
        pending.restart(id)
        start(id, model: model)
    }

    func remove(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        forgetCachedPicture(of: id)
        pending.remove(id)
        forgetRemoved()
    }

    func removeAll() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        pending.removeAll()
        forgetRemoved()
    }

    /// The draft as it would be sent, with the finished uploads taken out of the composer.
    /// Uploads still going stay, and join whatever is typed next.
    func setAside(with draft: String) -> String {
        let message = pending.message(with: draft)
        pending.removeUploaded()
        forgetRemoved()
        return message
    }

    /// Puts back a draft from `setAside(with:)` or from disk, and returns its text.
    func restore(from message: String) -> String {
        let restored = PendingUploads.restoring(from: message)
        pending.prepend(restored.uploads)
        return restored.text
    }

    private func start(_ id: UUID, model: AppModel) {
        guard let source = sources[id], tasks[id] == nil else { return }
        let report: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in self?.pending.progress(id, fraction: fraction) }
        }
        tasks[id] = Task { [weak self] in
            let data = await source.load()
            guard let self, !Task.isCancelled else { return }
            guard let data else {
                tasks[id] = nil
                pending.fail(id, message: Self.unreadable)
                return
            }
            let isImage = source.contentType.hasPrefix(Self.imageMIMEPrefix)
            if isImage {
                let preview = await UploadCard.thumbnail(from: data)
                guard !Task.isCancelled else { return }
                previews[id] = preview
            }

            let outcome = await model.upload(
                data, filename: source.filename, contentType: source.contentType, progress: report
            )
            guard !Task.isCancelled else { return }
            tasks[id] = nil
            switch outcome {
            case .success(let file):
                if isImage { AppModel.rememberImageData(data, at: file.path) }
                pending.finish(id, path: file.path, filename: file.filename)
            case .failure(let message):
                pending.fail(id, message: message)
            }
        }
    }

    /// A picture taken out before sending is never drawn, so its bytes need not stay cached.
    private func forgetCachedPicture(of id: UUID) {
        guard let upload = pending.items.first(where: { $0.id == id }), upload.isImage,
              case .uploaded(let path) = upload.state
        else { return }
        AppModel.forgetImageData(at: path)
    }

    private func forgetRemoved() {
        let kept = Set(pending.items.map(\.id))
        sources = sources.filter { kept.contains($0.key) }
        previews = previews.filter { kept.contains($0.key) }
    }
}

/// The composer's attachments, one card each, inside the field above the text.
struct ComposerUploadStrip: View {
    let uploads: ComposerUploads
    /// How far the cards sit from the field's edges.
    let inset: CGFloat

    @Environment(AppModel.self) private var model

    private static let spacing: CGFloat = 8

    var body: some View {
        if !uploads.pending.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: Self.spacing) {
                        ForEach(uploads.pending.items) { upload in
                            ComposerUploadCard(
                                upload: upload,
                                preview: uploads.previews[upload.id],
                                retry: { uploads.retry(upload.id, model: model) },
                                remove: { uploads.remove(upload.id) }
                            )
                        }
                    }
                }
                // A file just attached would otherwise land out of sight past the others.
                .onChange(of: uploads.pending.items.last?.id) { _, newest in
                    guard let newest else { return }
                    withAnimation(.snappy) { proxy.scrollTo(newest, anchor: .trailing) }
                }
            }
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, inset, for: .scrollContent)
            .padding(.top, inset)
            .transition(.opacity)
        }
    }
}

/// The card, with a restored draft's picture fetched back for it.
private struct ComposerUploadCard: View {
    let upload: PendingUpload
    let preview: Image?
    let retry: () -> Void
    let remove: () -> Void

    @Environment(AppModel.self) private var model
    /// A picture restored from a saved draft, fetched back from the realm.
    @State private var fetched: Image?

    var body: some View {
        UploadCard(
            upload: upload, thumbnail: preview ?? fetched, retry: retry, remove: remove
        )
        .task(id: upload.state) { await fetchRestoredPicture() }
    }

    private func fetchRestoredPicture() async {
        guard upload.isImage, preview == nil, fetched == nil, case .uploaded(let path) = upload.state else { return }
        guard let data = await model.imageData(at: path) else { return }
        fetched = await UploadCard.thumbnail(from: data)
    }
}

private extension UploadCard {
    /// Room for a wide picture to fill its square tile on a 3x screen.
    static let thumbnailPixels = 384

    static func thumbnail(from data: Data) async -> Image? {
        await Platform.decodedImage(from: data, maxPixelSize: thumbnailPixels)?.swiftUIImage
    }
}
