import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system.rawValue
    @ObservedObject private var community = CommunityStore.shared
    @State private var profile: LocalProfile?
    @State private var profileOwnerID: String?

    init() {
        let uid = CommunityStore.shared.uid
        _ = MusicProfileModel.shared
        _profileOwnerID = State(initialValue: uid)
        _profile = State(initialValue: uid.flatMap { LocalProfile.load(for: $0, migratingLegacy: true) })
    }

    var body: some View {
        Group {
            if community.uid == nil {
                NavigationStack { CommunityAccountView() }
            } else if profileOwnerID == community.uid, let profile {
                HomeView()
                    .environment(\.localProfile, profile)
                    .environment(\.saveLocalProfile, save)
            } else {
                NavigationStack {
                    ProfileForm(profile: nil, save: save)
                }.id(community.uid)
            }
        }
        .onChange(of: community.uid) { _, uid in
            MusicProfileModel.shared.accountChanged(to: uid)
            profile = nil
            profileOwnerID = uid
            profile = uid.flatMap { LocalProfile.load(for: $0) }
        }
        
        .task(id: scenePhase == .active ? community.uid : nil) {
            guard scenePhase == .active, let uid = community.uid else { return }
            while !Task.isCancelled && community.uid == uid {
                await community.acknowledgeDeliveries(expectedUID: uid)
                do {
                    try await Task.sleep(nanoseconds: 15_000_000_000)
                } catch {
                    break
                }
            }
        }
        
        .task(id: profile?.id) {
            if community.uid != nil && profile != nil { MusicProfileModel.shared.findMissingGenres() }
        }
        .task(id: profile?.photo) {
            if let uid = community.uid, let profile { await community.syncOwnPhoto(profile.photo, expectedUID: uid) }
        }
        .onChange(of: scenePhase) { _, phase in
            guard community.uid != nil, profile != nil else { return }
            if phase == .active { MusicProfileModel.shared.findMissingGenres() }
            else { MusicProfileModel.shared.pauseGenreLookup() }
        }
        .preferredColorScheme((AppAppearance(rawValue: appearance) ?? .system).colorScheme)
    }

    private func save(_ updated: LocalProfile) throws {
        guard let uid = community.uid else { throw CommunityError(message: "Sign in to save your profile.") }
        try updated.persist(for: uid)
        profileOwnerID = uid
        profile = updated
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
