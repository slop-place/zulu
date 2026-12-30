import Intents
import OSLog
import UIKit
import ZuluShare

/// What the app does for its share extension, which runs without the store or the account.
@MainActor
enum ShareSupport {
    private static let log = Logger(subsystem: "com.bwees.zulu", category: "share")

    /// Written when a sync catches up, for an app beside this one, and again as this one
    /// leaves the screen.
    static func publish(_ model: AppModel) async {
        guard let account = model.account, let store = model.storeForReading else { return }
        AccountStorage.shareAPIKey(for: account.email, with: ShareContainer.groupID)
        let shared = ShareDirectory.Account(realmURL: account.realmURL, email: account.email, userID: account.userID)
        do {
            let directory = try await Task.detached(priority: .userInitiated) {
                try JSONEncoder().encode(store.shareDirectory(for: shared))
            }.value
            guard model.account == account else { return }
            try ShareContainer.write(directory)
        } catch {
            log.error("Share directory not written: \(error.localizedDescription)")
        }
    }

    static func withdraw() {
        ShareContainer.clear()
        INInteraction.deleteAll()
    }

    static func suggestConversations(of model: AppModel) {
        model.messageSentHandler = { [weak model] source in
            guard let model, let account = model.account else { return }
            Task {
                let target = model.shareTarget(for: source)
                let picture = if let path = target.avatarURL { await model.imageData(at: path) } else { nil as Data? }
                guard model.account == account else { return }
                ShareSuggestion.donate(target, picture: picture.flatMap(UIImage.init(data:)))
            }
        }
    }
}

private extension AppModel {
    func shareTarget(for source: ConversationSource) -> ShareTarget {
        switch source {
        case .topic(let channelID, let name, let channelName):
            let channel = channel(channelID)
            let channelTitle = "#\(channel?.name ?? channelName)"
            let isForum = channel?.rendersAsForum ?? true
            return ShareTarget(
                place: .topic(channelID: channelID, name: name),
                title: isForum && !name.isEmpty ? name : channelTitle,
                subtitle: isForum && !name.isEmpty ? channelTitle : nil,
                avatarURL: nil
            )
        case .dm(let key):
            return ShareTarget(
                place: .direct(userIDs: key.split(separator: ",").compactMap { Int($0) }),
                title: title(forDM: key),
                subtitle: nil,
                avatarURL: soleParticipant(inDM: key).flatMap { users[$0]?.avatarURL }
            )
        }
    }
}
