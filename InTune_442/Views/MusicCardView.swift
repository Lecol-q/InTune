import SwiftUI

struct MusicCardView: View {
    @ObservedObject private var community = CommunityStore.shared
    @ObservedObject private var music = MusicProfileModel.shared
    @ObservedObject private var swipeFeedback = CardSwipeFeedback.shared

    private struct MusicSharingRequest: Equatable {
        let uid: String?
        let taste: MusicTaste?
        let active: Bool
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                ScrollView {
                    CommunityDiscoveryView()
                        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 10)
                        .frame(maxWidth: 560)
                        .frame(minHeight: geometry.size.height, alignment: .top)
                        .frame(maxWidth: .infinity)
                }
                if swipeFeedback.horizontalOffset != 0 {
                    let swipingLeft = swipeFeedback.horizontalOffset < 0
                    let tint: Color = swipingLeft ? .red : .green
                    LinearGradient(
                        stops: [
                            .init(color: tint.opacity(swipeFeedback.intensity), location: 0),
                            .init(color: tint.opacity(swipeFeedback.intensity * 0.55), location: 0.35),
                            .init(color: .clear, location: 0.8),
                            .init(color: .clear, location: 1)
                        ],
                        startPoint: swipingLeft ? .leading : .trailing,
                        endPoint: swipingLeft ? .trailing : .leading
                    )
                    .frame(width: geometry.size.width / 2, height: geometry.size.height)
                    .frame(maxWidth: .infinity, alignment: swipingLeft ? .leading : .trailing)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
        .background(InTuneBrand.pink.opacity(0.035))
        .navigationTitle("Discover")
        .inTuneCornerMark()
        .navigationBarTitleDisplayMode(.inline)
        .task(id: MusicSharingRequest(uid: community.uid, taste: music.taste, active: community.profile?.active == true)) {
            guard let uid = community.uid, music.connected, let taste = music.taste else { return }
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            await community.updateSharedMusic(taste, expectedUID: uid)
        }
    }
}

struct DemoBadge: View {
    var body: some View {
        Label("DEMO · Fictional people and music", systemImage: "sparkles")
            .font(.caption.bold()).foregroundStyle(InTuneBrand.pink)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(InTuneBrand.pink.opacity(0.09), in: Capsule())
    }
}

/// Original decorative artwork, not an album cover or a playback control.
struct MusicArtwork: View {
    let title: String
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18)
                .fill(LinearGradient(colors: [.indigo, InTuneBrand.pink, .pink], startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(alignment: .center, spacing: 6) {
                ForEach(0..<17) { index in
                    Capsule().fill(.white.opacity(0.65))
                        .frame(width: 5, height: CGFloat([18, 36, 54, 28, 72, 42, 88][index % 7]))
                }
            }.accessibilityHidden(true)
            VStack { Spacer(); Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(12).lineLimit(1) }
        }
        .frame(height: 104)
        .accessibilityLabel("Decorative music artwork for \(title)")
    }
}
