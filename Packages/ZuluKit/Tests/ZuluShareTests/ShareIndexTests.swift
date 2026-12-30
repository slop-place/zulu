import Foundation
import Testing
import ZuluShare

struct ShareIndexTests {
    private let design = ShareDirectory.Channel(
        id: 7, name: "design", isRestricted: false, isForum: true, topics: ["logo", "", "icons/mac"], generalTopic: ""
    )
    private let lounge = ShareDirectory.Channel(
        id: 8, name: "lounge", isRestricted: false, isForum: false, topics: ["today", "yesterday"],
        generalTopic: "general chat"
    )

    private func index(recents: [SharePlace] = []) -> ShareIndex {
        ShareIndex(ShareDirectory(
            account: .init(realmURL: URL(string: "https://zulip.example")!, email: "me@example.com", userID: 1),
            recents: recents,
            channels: [design, lounge],
            people: [
                .init(id: 1, name: "Me", email: nil, avatarURL: nil),
                .init(id: 2, name: "Zoë Quinn", email: "zoe@example.com", avatarURL: "/avatar/2"),
                .init(id: 3, name: "Ana Logofătu", email: nil, avatarURL: nil),
            ]
        ))
    }

    @Test(arguments: [
        SharePlace.topic(channelID: 7, name: "icons/mac"), .topic(channelID: 7, name: ""), .direct(userIDs: [1, 2]),
    ])
    func aPlaceSurvivesBeingWrittenDown(place: SharePlace) {
        #expect(SharePlace(rawValue: place.rawValue) == place)
    }

    @Test func targetsAreNamedAsTheAppNamesThem() {
        let index = index()
        #expect(index.target(for: .topic(channelID: 7, name: "logo"))?.subtitle == "#design")
        #expect(index.target(for: .topic(channelID: 7, name: ""))?.title == "general chat")
        #expect(index.target(for: lounge.chatPlace)?.title == "#lounge")
        #expect(index.target(for: .topic(channelID: 8, name: "yesterday"))?.place == lounge.chatPlace)
        #expect(index.target(for: .direct(userIDs: [1]))?.title == "Notes to self")
        #expect(index.target(for: .direct(userIDs: [1, 2]))?.avatarURL == "/avatar/2")
        #expect(index.target(for: .direct(userIDs: [1, 2, 3]))?.title == "Ana Logofătu, Zoë Quinn")
        #expect(index.target(for: .topic(channelID: 99, name: "gone")) == nil)
        #expect(index.target(for: .direct(userIDs: [1, 2, 99])) == nil)
    }

    @Test func aChatChannelIsListedOnceHoweverManyTopicsMoved() {
        let recents: [SharePlace] = [
            .topic(channelID: 8, name: "today"), .direct(userIDs: [1, 2]), .topic(channelID: 8, name: "yesterday"),
        ]
        #expect(index(recents: recents).results(for: "").conversations.map(\.title) == ["#lounge", "Zoë Quinn"])
    }

    @Test func aSearchReachesOlderTopicsAndPeopleOnce() {
        let index = index(recents: [.direct(userIDs: [1, 2])])
        let logo = index.results(for: "logo")
        #expect(logo.conversations.map(\.title) == ["logo"])
        #expect(logo.people.map(\.title) == ["Ana Logofătu"])
        let zoe = index.results(for: "zoe")
        #expect(zoe.conversations.map(\.title) == ["Zoë Quinn"])
        #expect(zoe.people.isEmpty)
    }
}

struct SharedTextTests {
    @Test(arguments: [
        (["Page title", "https://a.example"], "Page title\nhttps://a.example"),
        (["Read https://a.example", "https://a.example"], "Read https://a.example"),
        (["same", "same ", ""], "same"),
        (["short", "short and long"], "short and long"),
        (["https://a.example/1", "https://a.example/10"], "https://a.example/1\nhttps://a.example/10"),
    ])
    func repeatedPartsAreDropped(parts: [String], expected: String) {
        #expect(SharedText.draft(from: parts) == expected)
    }
}
