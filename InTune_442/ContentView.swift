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
                NavigationStack {
                    #if DEBUG
                    CommunityAccountView(creating: CommunityStore.resetOnboardingOnLaunch)
                    #else
                    CommunityAccountView()
                    #endif
                }
            } else if profileOwnerID == community.uid, let profile {
                HomeView()
                    .environment(\.localProfile, profile)
                    .environment(\.saveLocalProfile, save)
                    .environment(\.changeLocalBirthdate, changeBirthdate)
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

    private func save(_ draft: LocalProfile) throws {
        var updated = draft
        if let profile, profileOwnerID == community.uid {
            updated.birthDate = profile.birthDate
            updated.birthdateChanges = profile.birthdateChanges
        }
        try persist(updated)
    }

    private func changeBirthdate(_ date: Date) throws {
        guard var updated = profile, profileOwnerID == community.uid else {
            throw CommunityError(message: "Create your profile first.")
        }
        try updated.changeBirthdate(to: date)
        try persist(updated)
    }

    private func persist(_ updated: LocalProfile) throws {
        guard let uid = community.uid else { throw CommunityError(message: "Sign in to save your profile.") }
        try updated.persist(for: uid)
        profileOwnerID = uid
        profile = updated
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
