import Foundation
import Combine
import UIKit

@MainActor
final class CommunityStore: ObservableObject {
    static let shared = CommunityStore()
    @Published private(set) var uid: String?
    @Published private(set) var profile: CommunityProfile?
    @Published private(set) var candidates: [CommunityProfile] = []
    @Published private(set) var matches: [CommunityMatch] = []
    @Published private(set) var people: [String: CommunityProfile] = [:]
    @Published private(set) var profilePhotos: [String: Data] = [:]
    @Published private(set) var busy = false
    @Published var error: String?
    @Published private(set) var notices: String?
    @Published var matchCelebration: MatchCelebration?
    // Store the exact pass revision so a later swipe is respected even after a failed local save.
    private var restoredPasses: [String: String] = [:]
    private var hasLoadedMatches = false
    private var ownPhoto: Data?
    private var syncedPhotos: [String: Data] = [:]
    private let client: FirebaseCommunityClient
    var configured: Bool { client.config.configured }
    init(client: FirebaseCommunityClient? = nil) {
        let resolved = client ?? FirebaseCommunityClient()
        self.client = resolved
        uid = resolved.uid
        if let uid {
            restoredPasses = (try? MusicVault.read("restored-passes-" + resolved.config.projectID + "-" + uid, as: [String: String].self)) ?? [:]
        }
        DemoSession.shared.setCommunityConnected(uid != nil)
    }

    func signIn(email: String, password: String, create: Bool) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            try await client.signIn(email: email, password: password, create: create)
            uid = client.uid
            if let uid {
                restoredPasses = (try? MusicVault.read("restored-passes-" + client.config.projectID + "-" + uid, as: [String: String].self)) ?? [:]
            }
            DemoSession.shared.setCommunityConnected(uid != nil)
            profile = nil; candidates = []; matches = []; people = [:]; profilePhotos = [:]
            ownPhoto = nil; syncedPhotos = [:]; matchCelebration = nil
            hasLoadedMatches = false
            try await load()
        } catch { self.error = error.localizedDescription }
    }
    func signOut() {
        guard !busy else { return }
        do {
            try LocalTestProfiles.shared.clear()
            try client.signOut()
            uid = nil
            restoredPasses = [:]
            DemoSession.shared.setCommunityConnected(false)
            profile = nil; candidates = []; matches = []; people = [:]; profilePhotos = [:]
            ownPhoto = nil; syncedPhotos = [:]; matchCelebration = nil
            hasLoadedMatches = false
            error = nil; notices = nil
        } catch { self.error = error.localizedDescription }
    }
    func refresh() async {
        guard uid != nil, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do { try await load() } catch { self.error = error.localizedDescription }
    }
    private func load() async throws {
        guard let uid else { return }
        let priorMatchIDs = Set(matches.map(\.id))
        profile = try await client.get("profiles/" + uid).flatMap(CommunityProfile.init(document:))
        let documents = try await client.query(collection: "profiles", field: "active", operation: "EQUAL", value: .bool(true))
        let loaded = documents.compactMap(CommunityProfile.init(document:))
        let swipes = try await client.list("swipes/" + uid + "/outgoing")
        let reviewed = Set(swipes.filter { swipe in
            guard swipe.fields["decision"]?.stringValue == "pass",
                  let revision = swipe.fields["createdAt"]?.timestampValue else { return true }
            return restoredPasses[swipe.id] != revision
        }.map(\.id))
        let unseen = loaded.filter { $0.id != uid && $0.active && !reviewed.contains($0.id) }
        candidates = MusicCompatibility.rankedCandidates(unseen, for: profile)
        people = Dictionary(uniqueKeysWithValues: loaded.map { ($0.id, $0) })
        matches = try await fetchMatches(uid: uid)
        // Recover a mutual like if either client lost its response before creating a match.
        if profile?.active == true {
            let activeIDs = Set(loaded.map(\.id))
            for swipe in swipes where swipe.fields["decision"]?.stringValue == "like" && activeIDs.contains(swipe.id) {
                let id = CommunityMatch.identifier(uid, swipe.id)
                if !matches.contains(where: { $0.id == id }),
                   let reverse = try await client.get("swipes/\(swipe.id)/outgoing/\(uid)"),
                   reverse.fields["decision"]?.stringValue == "like" {
                    try await createMatch(uid: uid, other: swipe.id)
                }
            }
            matches = try await fetchMatches(uid: uid)
        }
        func refresh() async {
            guard uid != nil, !busy else { return }
            busy = true; error = nil
            defer { busy = false }
            do { try await load() } catch { self.error = error.localizedDescription }
        }
        if hasLoadedMatches, matchCelebration == nil,
           let newlyMatched = matches.first(where: { !priorMatchIDs.contains($0.id) }),
           let otherID = newlyMatched.otherID(than: uid) {
            matchCelebration = MatchCelebration(name: people[otherID]?.name ?? "your new match")
        }
        hasLoadedMatches = true
        if let ownPhoto {
            for match in matches { await syncPhoto(ownPhoto, in: match, ownerID: uid) }
        }
    }
    func compatibility(with person: CommunityProfile) -> MusicCompatibility.Result? {
        guard let uid, let profile, profile.id == uid, profile.active, person.id != uid else { return nil }
        return MusicCompatibility.compare(profile, person)
    }

    func syncOwnPhoto(_ photo: Data, expectedUID: String) async {
        guard uid == expectedUID, UIImage(data: photo) != nil else { return }
        ownPhoto = Self.matchSizedJPEG(photo)
        profilePhotos[expectedUID] = photo
        guard let ownPhoto else {
            notices = "Couldn’t prepare this photo for sharing. Choose a smaller image."
            return
        }
        for match in matches { await syncPhoto(ownPhoto, in: match, ownerID: expectedUID) }
    }

    func loadMatchedPhoto(for personID: String) async {
        guard let uid, profilePhotos[personID] == nil,
              let match = matches.first(where: { $0.members.contains(uid) && $0.members.contains(personID) }) else { return }
        do {
            guard let document = try await client.get("matches/\(match.id)/photos/\(personID)"),
                  let encoded = document.fields["photo"]?.bytesValue,
                  let photo = Data(base64Encoded: encoded), UIImage(data: photo) != nil,
                  self.uid == uid,
                  matches.contains(where: { $0.id == match.id && $0.members.contains(uid) && $0.members.contains(personID) }) else { return }
            profilePhotos[personID] = photo
        } catch {
            if self.uid == uid, matches.contains(where: { $0.id == match.id }) {
                notices = "Couldn’t load this match’s photo. Refresh Matches to try again."
            }
        }
    }

    private func syncPhoto(_ photo: Data, in match: CommunityMatch, ownerID: String) async {
        guard match.members.contains(ownerID), syncedPhotos[match.id] != photo else { return }
        do {
            try await client.put("matches/\(match.id)/photos/\(ownerID)", fields: [
                "ownerID": .string(ownerID), "photo": .bytes(photo)
            ])
            syncedPhotos[match.id] = photo
        } catch {
            notices = "Your photo couldn’t sync to a match yet. Refresh Matches to try again."
        }
    }

    private static func matchSizedJPEG(_ data: Data) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        var quality: CGFloat = 0.78
        for _ in 0..<7 {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= 700_000 { return jpeg }
            quality -= 0.08
        }
        return nil
    }

    func restorePassedProfiles() async {
        guard let uid, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let swipes = try await client.list("swipes/" + uid + "/outgoing")
            var restored = restoredPasses
            var count = 0
            for swipe in swipes where swipe.fields["decision"]?.stringValue == "pass" {
                if let revision = swipe.fields["createdAt"]?.timestampValue {
                    restored[swipe.id] = revision
                    count += 1
                }
            }
            try MusicVault.write(restored, key: "restored-passes-" + client.config.projectID + "-" + uid)
            restoredPasses = restored
            try await load()
            notices = count == 0 ? "You haven’t skipped anyone yet." : "Skipped profiles are back."
        } catch { self.error = error.localizedDescription }
    }

    func updateSharedMusic(_ taste: MusicTaste, expectedUID: String) async {
        // Serialize with profile edits and swipes, retaining the latest name, bio and visibility.
        while busy {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            guard uid == expectedUID else { return }
        }
        guard !Task.isCancelled, uid == expectedUID, let current = profile,
              current.id == expectedUID, current.active else { return }
        var updated = current
        updated.artists = Array(taste.topArtists.prefix(10)).map(\.name)
        updated.genres = Array(taste.genres.prefix(12)).map(\.name)
        updated.showcase = taste.showcaseTrack.map { $0.name + " — " + $0.artists.map(\.name).joined(separator: ", ") } ?? ""
        guard updated != current else { return }
        busy = true
        defer { busy = false }
        do {
            try await client.put("profiles/" + expectedUID, fields: updated.fields)
            guard uid == expectedUID else { return }
            profile = updated
            candidates = MusicCompatibility.rankedCandidates(candidates, for: updated)
        } catch {
            if !Task.isCancelled { self.error = "Couldn’t sync your music. Refresh Discover to try again." }
        }
    }

    private func fetchMatches(uid: String) async throws -> [CommunityMatch] {
        try await client.query(collection: "matches", field: "members", operation: "ARRAY_CONTAINS", value: .string(uid))
            .compactMap { document in
                let members = document.fields["members"]?.strings ?? []
                guard members.count == 2, members.contains(uid) else { return nil }
                return CommunityMatch(id: document.id, members: members,
                    createdAt: Self.date(document.fields["createdAt"]?.timestampValue))
            }.sorted { $0.createdAt > $1.createdAt }
    }

    func publish(name: String, age: Int, bio: String, taste: MusicTaste?) async {
        guard let uid, !busy else { return }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.count <= 60, (18...120).contains(age), bio.count <= 500 else {
            error = "Use a name up to 60 characters, age 18–120, and a bio up to 500 characters."; return
        }
        busy = true; error = nil; notices = nil; matchCelebration = nil
        defer { busy = false }
        let next = CommunityProfile(id: uid, name: cleaned, age: age, bio: bio,
            artists: taste?.topArtists.prefix(10).map(\.name) ?? profile?.artists ?? [],
            genres: taste?.genres.prefix(12).map(\.name) ?? profile?.genres ?? [],
            showcase: taste?.showcaseTrack.map { $0.name + " — " + $0.artists.map(\.name).joined(separator: ", ") } ?? (taste == nil ? profile?.showcase ?? "" : ""),
            active: true)
        do {
            try await client.put("profiles/" + uid, fields: next.fields)
            profile = next
            notices = "Profile saved. You’re visible in Discover."
            try await load()
        } catch { self.error = error.localizedDescription }
    }
    func hideProfile() async {
        guard let uid, var next = profile, !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        next.active = false
        do {
            try await client.put("profiles/" + uid, fields: next.fields)
            profile = next
            notices = "Profile hidden. You can still chat with your matches."
        } catch { self.error = error.localizedDescription }
    }

    func swipe(_ person: CommunityProfile, like: Bool) async {
        guard let uid, !busy else { return }
        guard profile?.active == true else { error = "Share your profile before swiping."; return }
        busy = true; error = nil; notices = nil; matchCelebration = nil
        defer { busy = false }
        do {
            try await client.put("swipes/\(uid)/outgoing/\(person.id)", fields: [
                "fromID": .string(uid), "toID": .string(person.id), "decision": .string(like ? "like" : "pass")
            ], timestamp: "createdAt")
            candidates.removeAll { $0.id == person.id }
            var didMatch = false
            if like, let reverse = try await client.get("swipes/\(person.id)/outgoing/\(uid)"),
               reverse.fields["decision"]?.stringValue == "like" {
                try await createMatch(uid: uid, other: person.id)
                notices = "You matched with \(person.name)! Open Matches to send a message."
                didMatch = true
            }
            matches = try await fetchMatches(uid: uid)
            if didMatch {
                if let ownPhoto, let newMatch = matches.first(where: { $0.members.contains(uid) && $0.members.contains(person.id) }) {
                    await syncPhoto(ownPhoto, in: newMatch, ownerID: uid)
                }
                matchCelebration = MatchCelebration(name: person.name)
            }
        } catch { self.error = error.localizedDescription }
    }

    private func createMatch(uid: String, other: String) async throws {
        let id = CommunityMatch.identifier(uid, other)
        do {
            try await client.put("matches/" + id, fields: ["members": .strings([uid, other].sorted())],
                                 timestamp: "createdAt", createOnly: true)
        } catch {
            let existing = try await fetchMatches(uid: uid)
            guard existing.contains(where: { $0.id == id }) else { throw error }
        }
    }

       private func createMatch(uid: String, other: String) async throws {
           let id = CommunityMatch.identifier(uid, other)
           do {
               try await client.put("matches/" + id, fields: ["members": .strings([uid, other].sorted())],
                                    timestamp: "createdAt", createOnly: true)
           } catch {
               let existing = try await fetchMatches(uid: uid)
               guard existing.contains(where: { $0.id == id }) else { throw error }
           }
       }
    
        func messages(in match: CommunityMatch) async throws -> [CommunityMessage] {
        guard let uid, match.members.contains(uid) else {
            throw CommunityError(message: "This chat is not available to your account.")
        }
        return try await client.list("matches/\(match.id)/messages", orderBy: "sentAt")
            .compactMap { doc in
                guard let text = doc.fields["text"]?.stringValue,
                      let sender = doc.fields["senderID"]?.stringValue else { return nil }
                return CommunityMessage(
                    id: doc.id,
                    senderID: sender,
                    text: text,
                    sentAt: Self.date(doc.fields["sentAt"]?.timestampValue),
                    deliveredAt: (doc.fields["deliveredAt"]?.timestampValue).map { Self.date($0) },
                    readAt: (doc.fields["readAt"]?.timestampValue).map { Self.date($0) }
                )
            }
    }

    func acknowledgeDeliveries(expectedUID: String) async {
        guard uid == expectedUID, !Task.isCancelled,
              let inbox = try? await fetchMatches(uid: expectedUID) else { return }

        for match in inbox {
            guard uid == expectedUID, !Task.isCancelled else { return }
            guard let messages = try? await messages(in: match) else { continue }

            for message in messages where message.senderID != expectedUID && message.deliveredAt == nil {
                guard uid == expectedUID, !Task.isCancelled else { return }
                try? await markDelivered(message, in: match, expectedUID: expectedUID)
            }
        }
    }

    func markDelivered(_ message: CommunityMessage, in match: CommunityMatch, expectedUID: String) async throws {
        guard uid == expectedUID, !Task.isCancelled, match.members.contains(expectedUID),
              message.senderID != expectedUID, message.deliveredAt == nil else { return }
        try await client.setServerTimestamp(
            "deliveredAt", at: "matches/\(match.id)/messages/\(message.id)"
        )
    }

    func markRead(_ message: CommunityMessage, in match: CommunityMatch, expectedUID: String) async throws {
        guard uid == expectedUID, !Task.isCancelled, match.members.contains(expectedUID),
              message.senderID != expectedUID, message.readAt == nil else { return }
        try await client.setServerTimestamp(
            "readAt", at: "matches/\(match.id)/messages/\(message.id)"
        )
    }
    
        func send(_ text: String, in match: CommunityMatch, messageID: String) async throws {
            guard let uid, match.members.contains(uid) else { throw CommunityError(message: "Match before messaging.") }
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, cleaned.count <= 2000 else { throw CommunityError(message: "Messages must contain 1–2,000 characters.") }
            try await client.put("matches/\(match.id)/messages/\(messageID)", fields: ["senderID": .string(uid), "text": .string(cleaned)],
                                 timestamp: "sentAt", createOnly: true)
        }
        private static func date(_ value: String?) -> Date {
            guard let value else { return .distantPast }
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value) ?? .distantPast
        }
    }
