import SwiftUI
import ZulipAPI
import ZuluCompose
import ZuluShare

/// One share, from opening the sheet to the last message sent.
@MainActor
@Observable
final class ShareModel {
    enum Outcome { case sent, cancelled }
    enum Phase { case composing, sending, sent }

    private static let unreadable = "The file could not be read."
    private static let signedOut = "You signed out of Zulu."
    /// How long the tick stays before the sheet closes.
    private static let sentPause = Duration.milliseconds(600)
    static let thumbnailSide: CGFloat = 64
    private static let thumbnailScale: CGFloat = 3

    /// Nil when nobody is signed in to the app.
    let index: ShareIndex?
    private let client: ZulipClient?
    private let content: SharedContent
    private let finish: (Outcome) -> Void

    var text = ""
    private(set) var phase = Phase.composing
    private(set) var selection: [ShareTarget] = []
    private(set) var uploads = PendingUploads()
    private(set) var thumbnails: [UUID: UIImage] = [:]
    private(set) var error: String?
    private(set) var pictures: [String: UIImage] = [:]
    private var isReadingText = true
    @ObservationIgnored private var providers: [UUID: NSItemProvider] = [:]
    /// Missing once a file could not be read, so that a retry reads it again.
    @ObservationIgnored private var files: [UUID: Task<SharedFile?, Never>] = [:]
    @ObservationIgnored private var sending: Task<Void, Never>?

    init(items: [NSExtensionItem], suggested: SharePlace?, finish: @escaping (Outcome) -> Void) {
        self.finish = finish
        content = SharedContent(items)
        if let directory = ShareContainer.read(), let apiKey = AccountStorage.apiKey(for: directory.account.email) {
            let account = directory.account
            index = ShareIndex(directory)
            client = ZulipClient(account: ZulipAccount(
                realmURL: account.realmURL, email: account.email, apiKey: apiKey, userID: account.userID
            ))
        } else {
            index = nil
            client = nil
        }
        if let target = suggested.flatMap({ index?.target(for: $0) }) { selection = [target] }
        load()
    }

    var canSend: Bool {
        phase == .composing && !isReadingText && !selection.isEmpty
            && (!uploads.isEmpty || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    func isSelected(_ target: ShareTarget) -> Bool {
        selection.contains { $0.place == target.place }
    }

    func toggle(_ target: ShareTarget) {
        if let index = selection.firstIndex(where: { $0.place == target.place }) {
            selection.remove(at: index)
        } else {
            selection.append(target)
        }
    }

    func removeFile(_ id: UUID) {
        providers[id] = nil
        files.removeValue(forKey: id)?.cancel()
        thumbnails[id] = nil
        uploads.remove(id)
    }

    /// Makes a failed file ready for the next Send, which alone uploads.
    func retryFile(_ id: UUID) {
        error = nil
        uploads.restart(id)
        if files[id] == nil { loadFile(id) }
    }

    func cancel() {
        guard phase != .sent else { return }
        sending?.cancel()
        close(.cancelled)
    }

    func loadPicture(at path: String) async {
        guard pictures[path] == nil, let data = try? await client?.picture(at: path) else { return }
        pictures[path] = await UIImage(data: data)?.byPreparingThumbnail(ofSize: ShareTargetIcon.pictureSize)
    }

    // MARK: loading

    private func load() {
        for provider in content.files {
            let isImage = SharedContent.contentType(of: provider).conforms(to: .image)
            let id = uploads.add(filename: SharedContent.name(of: provider), isImage: isImage)
            providers[id] = provider
            loadFile(id)
        }
        Task {
            let draft = await content.draft()
            // The person may have started typing while a slow app handed its text over.
            text = SharedText.draft(from: [text, draft])
            isReadingText = false
        }
    }

    private func loadFile(_ id: UUID) {
        guard let provider = providers[id] else { return }
        let reading = Task { [content] in await content.file(from: provider) }
        files[id] = reading
        Task {
            guard let file = await reading.value else {
                files[id] = nil
                return uploads.fail(id, message: Self.unreadable)
            }
            uploads.rename(id, to: file.url.lastPathComponent)
            thumbnails[id] = await SharedContent.thumbnail(
                of: file, side: Self.thumbnailSide, scale: Self.thumbnailScale
            )
        }
    }

    // MARK: sending

    func send() {
        guard canSend, let client else { return }
        guard ShareContainer.read()?.account == index?.directory.account else { return stop(because: Self.signedOut) }
        phase = .sending
        error = nil
        sending = Task {
            await uploadFiles(with: client)
            guard !Task.isCancelled else { return }
            if let failure = uploads.failure { return stop(because: failure) }
            do {
                try await sendMessages(with: client)
            } catch {
                guard !Task.isCancelled else { return }
                return stop(because: error.localizedDescription)
            }
            guard !Task.isCancelled else { return }
            phase = .sent
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            try? await Task.sleep(for: Self.sentPause)
            close(.sent)
        }
    }

    private func stop(because reason: String) {
        error = reason
        phase = .composing
    }

    private func close(_ outcome: Outcome) {
        content.discard()
        finish(outcome)
    }

    /// Files already up from a send that failed later on are not sent again.
    private func uploadFiles(with client: ZulipClient) async {
        await withTaskGroup { group in
            for upload in uploads.items {
                if case .uploaded = upload.state { continue }
                uploads.restart(upload.id)
                group.addTask { await self.uploadFile(upload.id, with: client) }
            }
        }
    }

    private func uploadFile(_ id: UUID, with client: ZulipClient) async {
        if files[id] == nil { loadFile(id) }
        guard let file = await files[id]?.value else { return uploads.fail(id, message: Self.unreadable) }
        do {
            let uploaded = try await client.upload(
                contentsOf: file.url, filename: file.url.lastPathComponent, contentType: file.contentType.preferredMIME
            ) { fraction in
                Task { @MainActor in self.uploads.progress(id, fraction: fraction) }
            }
            uploads.finish(id, path: uploaded.path, filename: uploaded.filename)
        } catch {
            uploads.fail(id, message: error.localizedDescription)
        }
    }

    /// After a failure, only the conversations still without the message stay selected.
    private func sendMessages(with client: ZulipClient) async throws {
        let content = uploads.message(with: text)
        for (position, target) in selection.enumerated() {
            do {
                try await client.send(content, to: target.place)
            } catch {
                selection.removeFirst(position)
                throw error
            }
            ShareSuggestion.donate(target, picture: target.avatarURL.flatMap { pictures[$0] })
        }
    }
}

private extension PendingUploads {
    var failure: String? {
        items.lazy.compactMap { if case .failed(let message) = $0.state { message } else { nil } }.first
    }
}

private extension ZulipClient {
    func send(_ content: String, to place: SharePlace) async throws {
        switch place {
        case .topic(let channelID, let name):
            _ = try await sendMessage(toChannel: channelID, topic: name, content: content)
        case .direct(let userIDs):
            let others = userIDs.filter { $0 != account?.userID }
            _ = try await sendMessage(toUsers: others.isEmpty ? userIDs : others, content: content)
        }
    }
}
