import Foundation

// The store uses real Firebase REST encoding against an isolated in-memory server.
enum MusicVault {
    static var data: [String: Data] = [:]
    static func read<T: Decodable>(_ key: String, as: T.Type) throws -> T? {
        try data[key].map { try JSONDecoder().decode(T.self, from: $0) }
    }
    static func write<T: Encodable>(_ value: T, key: String) throws { data[key] = try JSONEncoder().encode(value) }
    static func delete(_ key: String) throws { data[key] = nil }
}
@MainActor final class DemoSession {
    static let shared = DemoSession()
    func setCommunityConnected(_ connected: Bool) {}
}
@MainActor final class LocalTestProfiles {
    static let shared = LocalTestProfiles()
    func clear() throws {}
}

final class CompatibilityFirebaseMock: URLProtocol {
    static var profiles: [CommunityProfile] = []
    static var reviewed: [String] = ["reviewed", "liked"]
    static var revisions: [String: String] = [:]
    static var decisions: [String: String] = ["liked": "like"]
    static var sequence = 0
    static var publishedFields: [String: Any]?
    static var nextReadError: URLError.Code?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    private func body() -> [String: Any] {
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                bytes.append(contentsOf: buffer.prefix(count))
            }
        }
        return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] ?? [:]
    }
    private func document(_ profile: CommunityProfile) -> Any {
        let document = FirestoreDocument(name: "projects/fixture/databases/(default)/documents/profiles/" + profile.id,
                                         fields: profile.fields)
        return try! JSONSerialization.jsonObject(with: JSONEncoder().encode(document))
    }
    override func startLoading() {
        if request.httpMethod == "GET", let code = Self.nextReadError {
            Self.nextReadError = nil
            client?.urlProtocol(self, didFailWithError: URLError(code))
            return
        }
        var status = 200
        let payload: Any
        let path = request.url!.path
        if request.url!.host == "identitytoolkit.googleapis.com" {
            payload = ["localId": "alice", "idToken": "fixture-token", "refreshToken": "fixture-refresh", "expiresIn": "3600"]
        } else {
            precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture-token")
            if path.hasSuffix(":runQuery") {
                let query = body()["structuredQuery"] as! [String: Any]
                let collection = (query["from"] as! [[String: Any]])[0]["collectionId"] as! String
                payload = collection == "profiles" ? Self.profiles.map { ["document": document($0)] } : []
            } else if path.hasSuffix("profiles/alice") {
                payload = document(Self.profiles.first { $0.id == "alice" }!)
            } else if path.hasSuffix("swipes/alice/outgoing") {
                payload = ["documents": Self.reviewed.map { id in
                    ["name": "projects/fixture/databases/(default)/documents/swipes/alice/outgoing/" + id,
                     "fields": ["decision": ["stringValue": Self.decisions[id] ?? "pass"],
                                "createdAt": ["timestampValue": Self.revisions[id] ?? "2026-11-28T00:00:00Z"]]] as [String: Any]
                }]
            } else if path.hasSuffix(":commit") {
                let write = (body()["writes"] as! [[String: Any]])[0]
                let update = write["update"] as! [String: Any]
                let name = update["name"] as! String
                if name.contains("/swipes/alice/outgoing/") {
                    let id = name.components(separatedBy: "/").last!
                    if !Self.reviewed.contains(id) { Self.reviewed.append(id) }
                    Self.sequence += 1
                    Self.revisions[id] = "2026-11-28T00:01:" + String(format: "%02d", Self.sequence) + "Z"
                    let fields = update["fields"] as! [String: [String: String]]
                    Self.decisions[id] = fields["decision"]?["stringValue"]
                }
                if name.hasSuffix("profiles/alice") {
                    Self.publishedFields = update["fields"] as? [String: Any]
                    let fields = try! JSONDecoder().decode([String: FirestoreValue].self,
                        from: JSONSerialization.data(withJSONObject: Self.publishedFields!))
                    let profile = CommunityProfile(document: .init(name: name, fields: fields))!
                    Self.profiles[Self.profiles.firstIndex { $0.id == "alice" }!] = profile
                }
                payload = [:]
            } else { status = 404; payload = [:] }
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status,
            httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: payload))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct CommunityCompatibilityChecks {
    static func profile(_ id: String, artists: [String] = ["Summrs", "Drake"],
                        genres: [String] = ["pluggnb", "trap"], song: String = "Track — Summrs") -> CommunityProfile {
        .init(id: id, name: id, age: 22, bio: "Fixture", artists: artists, genres: genres, showcase: song, active: true)
    }
    @MainActor static func main() async throws {
        let mine = profile("alice")
        let same = profile("same")
        let different = profile("different", artists: ["Other artist"], genres: ["classical"], song: "Elsewhere — Other artist")
        let empty = profile("empty", artists: [], genres: [], song: "")
        precondition(MusicCompatibility.compare(mine, same).score == 100)
        precondition(MusicCompatibility.compare(mine, different).score == 0)
        precondition(MusicCompatibility.compare(mine, empty).score == nil)
        var james = empty
        james.name = "James"
        precondition(MusicCompatibility.compare(mine, james).explanation == "James hasn’t shared music yet.")
        precondition(MusicCompatibility.compare(james, mine).explanation == "James hasn’t shared music yet.")
        precondition(MusicCompatibility.compare(empty, empty).explanation == "Both profiles are waiting for music.")
        let missingGenres = profile("missing", genres: [])
        precondition(MusicCompatibility.compare(mine, missingGenres).score == 100, "Absent genres must not count as disagreement")
        let normalized = profile("normalized", artists: [" SUMMRS ", "drake"], genres: [" PLUGGNB ", "trap"], song: "track — summrs")
        precondition(MusicCompatibility.compare(mine, normalized).score == 100)
        let duplicate = profile("duplicate", artists: ["Summrs", "SUMMRS", "Drake"], genres: ["pluggnb", "PLUGGNB", "trap"])
        precondition(MusicCompatibility.compare(mine, duplicate).score == 100)
        precondition(MusicCompatibility.normalizedGenre("Hip-Hop") == "hip hop")
        precondition(MusicCompatibility.normalizedGenre("RNB") == "r&b")
        precondition(MusicCompatibility.normalizedGenre("plugg") != MusicCompatibility.normalizedGenre("pluggnb"))
        let favorites = profile("favorites", artists: ["Summrs", "Other"], genres: [], song: "")
        let lowRank = profile("low", artists: ["Other", "Summrs"], genres: [], song: "")
        let target = profile("target", artists: ["Summrs"], genres: [], song: "")
        precondition(MusicCompatibility.compare(favorites, target).score! > MusicCompatibility.compare(lowRank, target).score!)
        precondition(MusicCompatibility.compare(mine, profile("bad-song", song: "Track")).songOverlap == nil)
        precondition(MusicCompatibility.compare(mine, profile("namesake", song: "Track — Different artist")).songOverlap == 0)
        precondition(MusicCompatibility.compare(target, target).limitedData)
        for a in [mine, same, different, empty, missingGenres, duplicate] {
            for b in [mine, same, different, empty, missingGenres, duplicate] {
                let ab = MusicCompatibility.compare(a, b)
                precondition(ab == MusicCompatibility.compare(b, a), "Scores and explanations must be symmetric")
                precondition(ab.score == nil || (0...100).contains(ab.score!))
            }
        }
        var hidden = profile("hidden")
        hidden.active = false
        let order = MusicCompatibility.rankedCandidates([empty, different, same, mine, hidden], for: mine)
        precondition(order.map(\.id) == ["same", "different", "empty"])

        CompatibilityFirebaseMock.profiles = [mine, different, profile("reviewed"), profile("liked"), same, empty, hidden]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CompatibilityFirebaseMock.self]
        let client = FirebaseCommunityClient(config: .init(projectID: "fixture", apiKey: "fixture-key"), http: URLSession(configuration: configuration))
        let store = CommunityStore(client: client)
        await store.signIn(email: "alice@example.test", password: "fixture-password", create: false)
        precondition(store.error == nil)
        precondition(store.candidates.map(\.id) == ["same", "different", "empty"], "Normal Firebase load must rank real shared accounts and exclude reviewed/self/hidden")
        precondition(store.compatibility(with: same)?.score == 100)
        let previousCandidates = store.candidates
        CompatibilityFirebaseMock.nextReadError = .cancelled
        await store.refresh()
        precondition(store.error == nil && !store.busy, "Cancelled refreshes must not show an error or leave loading stuck")
        precondition(store.candidates == previousCandidates, "Cancelling a refresh must retain existing profiles")
        CompatibilityFirebaseMock.nextReadError = .notConnectedToInternet
        await store.refresh()
        precondition(store.error != nil && !store.busy, "Real network failures must still be visible")
        await store.refresh()
        precondition(store.error == nil, "A successful refresh must clear the previous network error")
        await store.swipe(same, like: false)
        await store.refresh()
        precondition(!store.candidates.contains { $0.id == same.id }, "Refresh must not resurface a reviewed profile")
        await store.restorePassedProfiles()
        precondition(store.error == nil)
        precondition(store.candidates.contains { $0.id == same.id } && store.candidates.contains { $0.id == "reviewed" })
        precondition(!store.candidates.contains { $0.id == "liked" }, "Restoring skips must preserve likes")
        await store.refresh()
        precondition(store.candidates.contains { $0.id == same.id }, "Restored skips must survive refresh")
        await store.swipe(same, like: false)
        let relaunched = CommunityStore(client: client)
        await relaunched.refresh()
        precondition(!relaunched.candidates.contains { $0.id == same.id }, "A new pass revision must override the old restore marker")

        await store.publish(name: "Alice", age: 22, bio: "Updated bio", taste: nil)
        precondition(store.error == nil)
        precondition(store.profile?.artists == mine.artists && store.profile?.genres == mine.genres && store.profile?.showcase == mine.showcase,
            "Editing profile details on a second phone must preserve already shared music")
        let published = CompatibilityFirebaseMock.publishedFields!
        precondition(Set(published.keys) == Set(mine.fields.keys), "Existing deployed profile rules must accept the same field contract")
        let imported = MusicTasteBuilder.build(artists: [.init(id: "sza", name: "SZA", genres: ["r&b"], external_urls: nil)], tracks: [])
        await store.updateSharedMusic(imported, expectedUID: "alice")
        precondition(store.profile?.artists == ["SZA"] && store.profile?.genres == ["r&b"])
        precondition(store.profile?.name == "Alice" && store.profile?.bio == "Updated bio" && store.profile?.active == true)
        await store.updateSharedMusic(MusicTasteBuilder.build(artists: [], tracks: []), expectedUID: "different-account")
        precondition(store.profile?.artists == ["SZA"], "Stale music tasks cannot write to another account")

        store.signOut()
        precondition(store.candidates.isEmpty && store.compatibility(with: same) == nil)
        print("Real-profile compatibility checks passed: score boundaries, ranking, missing music, aliases, duplicate handling, song identity, Firebase read/write flow, swipes, profile updates, and sign-out.")
    }
}
