import Foundation

/// Compares the public music fields actually shared by two Firebase accounts.
enum MusicCompatibility {
    struct Result: Equatable {
        let score: Int?
        let sharedArtists: [String]
        let sharedGenres: [String]
        let sharedShowcase: Bool
        let artistOverlap: Double?
        let genreOverlap: Double?
        let songOverlap: Double?
        let limitedData: Bool
        let missingMusicMessage: String?

        var explanation: String {
            if score == nil { return missingMusicMessage ?? "Add music to compare your tastes." }
            if let artist = sharedArtists.first { return "You both listen to \(artist)." }
            if sharedShowcase { return "You chose the same showcase song." }
            if !sharedGenres.isEmpty { return "Shared genres: " + sharedGenres.prefix(3).joined(separator: ", ") }
            return "Different favorites to explore together."
        }
    }

    static func compare(_ left: CommunityProfile, _ right: CommunityProfile) -> Result {
        let artistsA = ranked(left.artists, limit: 10, normalize: normalizedName)
        let artistsB = ranked(right.artists, limit: 10, normalize: normalizedName)
        let genresA = ranked(left.genres, limit: 12, normalize: normalizedGenre)
        let genresB = ranked(right.genres, limit: 12, normalize: normalizedGenre)
        let artists = overlap(artistsA, artistsB)
        let genres = overlap(genresA, genresB)
        let songA = showcaseKey(left.showcase)
        let songB = showcaseKey(right.showcase)
        let songs: Double? = songA != nil && songB != nil ? (songA == songB ? 1 : 0) : nil
        var totalWeight = 0.0
        var totalScore = 0.0
        for (signal, weight) in [(artists, 0.50), (genres, 0.35), (songs, 0.15)] {
            if let signal {
                totalWeight += weight
                totalScore += signal * weight
            }
        }
        let score = totalWeight > 0 ? Int((100 * totalScore / totalWeight).rounded()) : nil
        let sharedArtistKeys = sharedKeys(artistsA, artistsB)
        let sharedArtistNames = sharedArtistKeys.map { key in
            (left.artists + right.artists).filter { normalizedName($0) == key }.sorted().first ?? key
        }
        var missingMessage: String?
        if score == nil {
            let leftHasMusic = !artistsA.isEmpty || !genresA.isEmpty || songA != nil
            let rightHasMusic = !artistsB.isEmpty || !genresB.isEmpty || songB != nil
            if !leftHasMusic && !rightHasMusic {
                missingMessage = "Both profiles are waiting for music."
            } else if !leftHasMusic {
                missingMessage = "\(left.name) hasn’t shared music yet."
            } else if !rightHasMusic {
                missingMessage = "\(right.name) hasn’t shared music yet."
            } else {
                missingMessage = "Add top artists or genres to both profiles to compare your tastes."
            }
        }
        return Result(score: score, sharedArtists: sharedArtistNames,
            sharedGenres: sharedKeys(genresA, genresB), sharedShowcase: songs == 1,
            artistOverlap: artists, genreOverlap: genres, songOverlap: songs,
            limitedData: artists == nil || min(artistsA.count, artistsB.count) < 5 || totalWeight < 0.85,
            missingMusicMessage: missingMessage)
    }

    /// Candidates already exclude reviewed users in CommunityStore. Unknown scores sort last.
    static func rankedCandidates(_ candidates: [CommunityProfile], for viewer: CommunityProfile?) -> [CommunityProfile] {
        guard let viewer else { return candidates }
        return candidates.filter { $0.active && $0.id != viewer.id }
            .map { (person: $0, result: compare(viewer, $0)) }
            .sorted {
                let left = $0.result.score ?? -1
                let right = $1.result.score ?? -1
                if left != right { return left > right }
                // A sparse perfect overlap should not win a tie over a fuller comparison.
                if $0.result.limitedData != $1.result.limitedData { return !$0.result.limitedData }
                return $0.person.id < $1.person.id
            }.map(\.person)
    }

    static func normalizedName(_ value: String) -> String {
        value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func normalizedGenre(_ value: String) -> String {
        let cleaned = normalizedName(value)
            .replacingOccurrences(of: "hip-hop", with: "hip hop")
            .replacingOccurrences(of: "r & b", with: "r&b")
            .replacingOccurrences(of: "\\brnb\\b", with: "r&b", options: .regularExpression)
        let aliases = ["rhythm and blues": "r&b", "pop music": "pop", "rock music": "rock"]
        return aliases[cleaned] ?? cleaned
    }

    /// Title alone can identify several songs. Require the artist portion too.
    private static func showcaseKey(_ display: String) -> String? {
        let parts = display.components(separatedBy: " — ")
        guard parts.count >= 2 else { return nil }
        let title = normalizedName(parts[0])
        let artist = normalizedName(parts.dropFirst().joined(separator: " — "))
        guard !title.isEmpty, !artist.isEmpty else { return nil }
        return title + " — " + artist
    }

    private static func ranked(_ values: [String], limit: Int,
                               normalize: (String) -> String) -> [String: Double] {
        var weights: [String: Double] = [:]
        for value in values {
            let key = normalize(value)
            guard !key.isEmpty, weights[key] == nil else { continue }
            guard weights.count < limit else { break }
            weights[key] = 1 / sqrt(Double(weights.count + 1))
        }
        let total = weights.values.reduce(0, +)
        guard total > 0 else { return [:] }
        return weights.mapValues { $0 / total }
    }

    private static func overlap(_ left: [String: Double], _ right: [String: Double]) -> Double? {
        guard !left.isEmpty, !right.isEmpty else { return nil }
        let overlap = left.keys.sorted().reduce(0.0) { $0 + min(left[$1] ?? 0, right[$1] ?? 0) }
        return min(1, max(0, overlap))
    }

    private static func sharedKeys(_ left: [String: Double], _ right: [String: Double]) -> [String] {
        left.keys.filter { right[$0] != nil }.sorted {
            let a = min(left[$0] ?? 0, right[$0] ?? 0)
            let b = min(left[$1] ?? 0, right[$1] ?? 0)
            return a == b ? $0 < $1 : a > b
        }
    }
}
