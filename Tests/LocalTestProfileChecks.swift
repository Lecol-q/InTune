import Foundation

enum MusicVault {
    static var deleted: [String] = []
    static func read<T: Decodable>(_ key: String, as: T.Type) throws -> T? { nil }
    static func write<T: Encodable>(_ value: T, key: String) throws {}
    static func delete(_ key: String) throws { deleted.append(key) }
}
@main struct LocalTestProfileChecks {
    @MainActor static func main() throws {
        var saved: [String: LocalTestProfiles.Entry] = [:]
        let tests = LocalTestProfiles(initial: [:], persist: { saved = $0 })
        let people = LocalTestProfile.women
        precondition(people.count == 3 && Set(people.map(\.id)).count == 3)
        precondition(people.allSatisfy { $0.age >= 18 })
        for person in people {
            let shared = person.musicProfile
            precondition(shared.artists.count == 5 && !shared.genres.isEmpty && !shared.showcase.isEmpty)
            precondition(MusicCompatibility.compare(shared, shared).score == 100,
                "Every sample profile must supply all three scoring signals")
        }
        let listener = CommunityProfile(id: "listener", name: "Listener", age: 22, bio: "",
            artists: ["Freddie Gibbs", "Madlib", "MF DOOM"], genres: ["jazz rap", "boom bap"],
            showcase: "Crime Pays — Freddie Gibbs & Madlib", active: true)
        let scores = people.map { MusicCompatibility.compare(listener, $0.musicProfile).score! }
        precondition(scores[2] > scores[0] && scores[2] > scores[1],
            "Scores must reflect the viewer's music instead of canned test percentages")
        precondition(!tests.like(people[0], signedIn: false))
        precondition(!tests.send("hello", to: people[0], signedIn: true))
        tests.pass(people[1], signedIn: true)
        precondition(tests.remaining.count == 2)
        precondition(tests.like(people[0], signedIn: true))
        tests.restorePassed()
        precondition(tests.isMatched(people[0]) && tests.remaining.count == 2)
        for person in people {
            precondition(tests.like(person, signedIn: true))
            precondition(tests.messages(for: person).count == 1)
            precondition(tests.messages(for: person)[0].text == person.greeting)
            precondition(!tests.messages(for: person)[0].sentByMe)
            precondition(tests.like(person, signedIn: true))
            precondition(tests.messages(for: person).count == 1, "Don't repeat scripted greetings")
        }
        precondition(tests.matched.count == 3 && tests.remaining.isEmpty)
        precondition(people.allSatisfy { tests.unreadCount(for: $0) == 1 })
        precondition(tests.markRead(people[0]))
        precondition(tests.unreadCount(for: people[0]) == 0)
        precondition(tests.unreadCount(for: people[1]) == 1, "Reading Ava must not mark Maya's chat read")
        precondition(saved[people[0].id]?.lastReadMessageID != nil, "Read status must persist")
        precondition(tests.send("  hi Ava  ", to: people[0], signedIn: true))
        precondition(tests.messages(for: people[0]).last?.text == "hi Ava")
        precondition(tests.unreadCount(for: people[0]) == 0, "Sending a message must not light your own unread indicator")
        precondition(tests.messages(for: people[1]).count == 1 && tests.messages(for: people[2]).count == 1)
        precondition(!tests.send("hello", to: people[1], signedIn: false))
        precondition(!tests.send(" \n ", to: people[1], signedIn: true))
        precondition(!tests.send(String(repeating: "x", count: 2001), to: people[1], signedIn: true))
        let stored = try JSONEncoder().encode(saved)
        let restored = LocalTestProfiles(initial: try JSONDecoder().decode([String: LocalTestProfiles.Entry].self, from: stored), persist: { _ in })
        precondition(restored.matched.count == 3 && restored.messages(for: people[0]).count == 2)
        precondition(restored.unreadCount(for: people[0]) == 0 && restored.unreadCount(for: people[1]) == 1)
        let legacy = Data(#"{"matched":true,"passed":false,"messages":[]}"#.utf8)
        let migrated = try JSONDecoder().decode(LocalTestProfiles.Entry.self, from: legacy)
        precondition(migrated.lastReadMessageID == nil, "Existing chats must decode without a read marker")
        precondition(tests.reset())
        precondition(tests.matched.isEmpty && tests.remaining.count == 3)
        precondition(saved.isEmpty, "Reset must persist, not just restore the cards in memory")
        precondition(people.allSatisfy { tests.messages(for: $0).isEmpty })
        precondition(tests.like(people[0], signedIn: true))
        precondition(tests.messages(for: people[0]).count == 1)
        precondition(tests.messages(for: people[0])[0].text == people[0].greeting)
        struct SaveError: Error {}
        let failing = LocalTestProfiles(initial: [:], persist: { _ in throw SaveError() })
        precondition(!failing.like(people[0], signedIn: true) && failing.matched.isEmpty && failing.error != nil)
        let failedReset = LocalTestProfiles(initial: restored.entries, persist: { _ in throw SaveError() })
        precondition(!failedReset.reset() && failedReset.matched.count == 3)
        precondition(failedReset.messages(for: people[0]).count == 2, "A failed reset must preserve chats")
        try restored.clear()
        precondition(restored.matched.isEmpty && restored.remaining.count == 3)
        precondition(MusicVault.deleted == ["test-profile-matches"])
        print("Local test profile checks passed: three adult fixtures, sign-in gate, automatic matches, first messages, separate chats, persistence, validation, reset, save failures.")
    }
}
