import SwiftUI

struct CompatibilitySummaryView: View {
    let result: MusicCompatibility.Result

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(result.score.map { "\($0)% music overlap" } ?? "Waiting for music",
                  systemImage: "waveform.path")
                .font(.subheadline.weight(.semibold)).foregroundStyle(InTuneBrand.pink)
            Text(result.explanation).font(.caption).foregroundStyle(.secondary)
            if result.score != nil {
                DisclosureGroup("How your music compares") {
                    VStack(alignment: .leading, spacing: 5) {
                        signal("Top artists", result.artistOverlap)
                        signal("Genre tags", result.genreOverlap)
                        if result.songOverlap != nil {
                            Text(result.sharedShowcase ? "Same showcase song" : "Different showcase songs")
                        } else { Text("Showcase song comparison unavailable") }
                        if !result.sharedGenres.isEmpty {
                            Text("Shared genres: " + result.sharedGenres.prefix(3).joined(separator: ", "))
                        }
                        if result.limitedData { Text("Limited music data in one or both shared profiles.") }
                        Text("Calculated from the music you each shared on InTune.")
                    }.font(.caption2).foregroundStyle(.secondary)
                }.font(.caption)
            }
        }
    }

    @ViewBuilder private func signal(_ name: String, _ value: Double?) -> some View {
        if let value { Text("\(name): \(Int((100 * value).rounded()))% overlap") }
        else { Text("\(name): more music needed") }
    }
}
