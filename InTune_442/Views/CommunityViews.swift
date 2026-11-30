import SwiftUI

struct CommunityAccountView: View {
    @Environment(\.localProfile) private var localProfile
    @ObservedObject private var community = CommunityStore.shared
    @ObservedObject private var music = MusicProfileModel.shared
    @State private var email = ""
    @State private var password = ""
    @State private var creating: Bool
    @State private var name = ""
    @State private var bio = ""

    init(creating: Bool = false) {
        _creating = State(initialValue: creating)
    }

    private enum Field: Hashable { case email, password }

    @FocusState private var focusedField: Field?

    private var canAuthenticate: Bool {
        !community.busy && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !community.configured {
                    accountCard {
                        Text("Account unavailable").font(.title3.bold())
                        Text("We couldn’t connect your account. Please try again later.")
                            .foregroundStyle(.secondary)
                    }
                } else if community.uid == nil {
                    accountHeader
                    credentials
                } else {
                    sharedProfile
                }
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            LinearGradient(colors: [InTuneBrand.pink.opacity(0.22), Color(uiColor: .systemBackground)],
                           startPoint: .topLeading, endPoint: .center)
                .ignoresSafeArea()
        }
        .tint(InTuneBrand.pink)
        .navigationTitle(community.uid == nil ? "InTune account" : "Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .task { await community.refresh(); fillProfile() }
    }

    private var accountHeader: some View {
        VStack(spacing: 8) {
            Image("InTuneMark")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .accessibilityHidden(true)
            InTuneLogoView()
                .accessibilityRemoveTraits(.isHeader)
            Text(creating ? "Create your account" : "Welcome back")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text(creating ? "Meet people who share your music taste." : "Sign in to find your matches.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var credentials: some View {
        accountCard {
            input("Email", icon: "envelope", focused: focusedField == .email) {
                TextField("you@example.com", text: $email)
                    .accessibilityLabel("Email")
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }
            }
            input("Password", icon: "lock", focused: focusedField == .password) {
                SecureField(creating ? "Choose a password" : "Enter your password", text: $password)
                    .accessibilityLabel("Password")
                    .textContentType(creating ? .newPassword : .password)
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(authenticate)
            }
            status
            Button(action: authenticate) {
                primaryLabel(creating ? "Create account" : "Sign in", icon: "arrow.right")
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(!canAuthenticate)

            Button {
                creating.toggle()
                community.error = nil
            } label: {
                Text(creating ? "Already have an account? Sign in" : "New to InTune? Create an account")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(community.busy)
        }
    }

    private var sharedProfile: some View {
        VStack(spacing: 16) {
            accountCard {
                Text("Your shared profile")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                input("Name", icon: "person") {
                    TextField("Your name", text: $name)
                        .accessibilityLabel("Name")
                        .textContentType(.givenName)
                }
                if let localProfile {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let age = localProfile.age(at: context.date) {
                            LabeledContent("Age", value: String(age))
                                .font(.subheadline)
                        }
                    }
                }
                input("About you", icon: "text.alignleft") {
                    TextField("A little about you", text: $bio, axis: .vertical)
                        .accessibilityLabel("About you")
                        .lineLimit(3...5)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Discover shows your name, age, bio, and music. Your email stays private and only mutual matches can see your photo.")
                    if music.taste == nil {
                        Text("Connect Spotify in My music to add your favorites.")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                status
                Button {
                    guard let age = localProfile?.age() else { return }
                    Task { await community.publish(name: name, age: age, bio: bio, taste: music.taste) }
                } label: {
                    primaryLabel(community.profile?.active == true ? "Save changes" : "Start discovering",
                                 icon: "arrow.right")
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(community.busy || localProfile == nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if community.profile?.active == true {
                    Button("Hide profile", role: .destructive) { Task { await community.hideProfile() } }
                        .disabled(community.busy)
                }
            }
            accountCard {
                Button("Sign out", role: .destructive) { community.signOut() }
                    .disabled(community.busy)
                if community.profile?.active == true {
                    Text("Your profile stays visible when you sign out.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if community.busy {
            ProgressView("Just a moment…").font(.subheadline)
        }
        if let error = community.error {
            Label(error, systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.red)
                .accessibilityAddTraits(.updatesFrequently)
        }
        if let notice = community.notices {
            Label(notice, systemImage: "checkmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func authenticate() {
        guard canAuthenticate else { return }
        focusedField = nil
        Task {
            await community.signIn(email: email, password: password, create: creating)
            password = ""
            fillProfile()
        }
    }

    private func primaryLabel(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .foregroundStyle(Color(red: 0.15, green: 0.07, blue: 0.09))
            .frame(maxWidth: .infinity, minHeight: 28)
    }

    private func accountCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 16, content: content)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 24))
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .strokeBorder(InTuneBrand.pink.opacity(0.24))
                    .allowsHitTesting(false)
            }
    }

    private func input<Content: View>(_ label: String, icon: String, focused: Bool = false,
                                      @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                content()
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .frame(minHeight: 50)
            .background(Color(uiColor: .systemBackground), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(focused ? InTuneBrand.pink : Color.secondary.opacity(0.28),
                                  lineWidth: focused ? 2 : 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private func fillProfile() {
        if let p = community.profile {
            name = p.name
            bio = p.bio
        } else if let localProfile {
            name = localProfile.name
            bio = localProfile.bio
        }
    }
}

struct CommunityDiscoveryView: View {
    @ObservedObject private var community = CommunityStore.shared
    @ObservedObject private var music = MusicProfileModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("People on InTune").font(.title3.bold())
                Spacer()
            }
            if !community.configured || community.uid == nil {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Set up your InTune account and share your profile to discover your teammates.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    NavigationLink("Open InTune account") { CommunityAccountView() }
                        .buttonStyle(.borderedProminent).tint(InTuneBrand.pink)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 22))
            } else if community.profile?.active != true {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Share your profile to start discovering people.").font(.subheadline)
                    NavigationLink("Share my profile") { CommunityAccountView() }
                        .buttonStyle(.borderedProminent).tint(InTuneBrand.pink)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 22))
            } else if let person = community.candidates.first {
                VStack(alignment: .leading, spacing: 9) {
                    if let showcaseSong = ShowcaseSong.shared(person.showcase) {
                        SongAlbumArtwork(song: showcaseSong)
                    } else {
                        MusicArtwork(title: "InTune Sessions")
                    }
                    HStack(spacing: 8) {
                        Text("\(person.name), \(person.age)").font(.title2.bold()).lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "headphones").foregroundStyle(InTuneBrand.pink)
                    }
                    Text(person.bio).font(.subheadline).lineLimit(3)
                    if let compatibility = community.compatibility(with: person) {
                        CompatibilitySummaryView(result: compatibility)
                    }
                    if let song = ShowcaseSong.shared(person.showcase) {
                        ShowcaseSongCard(song: song, compact: true)
                    } else if !person.showcase.isEmpty {
                        Label(person.showcase, systemImage: "music.note").font(.subheadline).lineLimit(1)
                    }
                    if !person.genres.isEmpty {
                        GenreTags(genres: Array(person.genres.prefix(4)), compact: true)
                        if person.genres.count > 4 {
                            Text("+\(person.genres.count - 4) more genres")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if !person.artists.isEmpty {
                        Text(person.artists.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Text("Photos stay hidden before a mutual match.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(InTuneBrand.pink.opacity(0.2)))
                .shadow(color: InTuneBrand.pink.opacity(0.1), radius: 12, y: 5)
                .id(person.id)
                .horizontalCardSwipe(enabled: !community.busy) { liked in
                    Task { await community.swipe(person, like: liked) }
                }
                HStack(spacing: 14) {
                    Button { Task { await community.swipe(person, like: false) } } label: {
                        Label("Skip", systemImage: "xmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered).tint(.secondary)
                    Button { Task { await community.swipe(person, like: true) } } label: {
                        Label("Like", systemImage: "heart.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(InTuneBrand.pink)
                }
                .controlSize(.regular)
                .padding(.horizontal, 20)
                Text("Swipe left to skip, right to like.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .center)
                if community.busy { ProgressView().frame(maxWidth: .infinity) }
            } else {
                Text("No new profiles yet. New profiles will appear when others sign in and share their profiles.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let error = community.error { Text(error).font(.footnote).foregroundStyle(.red) }
            if let notice = community.notices { Text(notice).font(.footnote).foregroundStyle(InTuneBrand.pink) }
            if community.uid != nil {
                Button("Refresh people and matches") {
                    Task {
                        await community.refresh()
                        if let uid = community.uid, music.connected, let taste = music.taste {
                            await community.updateSharedMusic(taste, expectedUID: uid)
                        }
                    }
                }.disabled(community.busy).font(.caption)
                Button("Show skipped profiles") { Task { await community.restorePassedProfiles() } }
                    .disabled(community.busy).font(.caption)
            }
        }
        .task { await community.refresh() }
    }
}

struct CommunityChatView: View {
    private struct PendingMessage: Identifiable, Equatable {
        let id: String
        let text: String
        let date: Date
        var failed = false
    }

    let match: CommunityMatch
    let name: String
    @ObservedObject private var community = CommunityStore.shared
    @State private var messages: [CommunityMessage] = []
    @State private var draft = ""
    @State private var error: String?
    @State private var sending = false
    @State private var pending: PendingMessage?
    @State private var pendingMessageID: String?
    @State private var pendingText: String?
    @State private var confirmingUnmatch = false
    @State private var unmatching = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(messages) { message in
                            let mine = message.senderID == community.uid
                            bubble(text: message.text, mine: mine, time: message.sentAt,
                                   receipt: mine ? receiptText(for: message) : nil,
                                   receiptColor: message.readAt == nil ? .secondary : InTuneBrand.pink)
                                .id(message.id)
                        }
                        if let pending, !messages.contains(where: { $0.id == pending.id }) {
                            bubble(text: pending.text, mine: true, time: pending.date,
                                   receipt: pending.failed ? "Not delivered. Tap send to retry" : "Sending…",
                                   receiptColor: pending.failed ? .red : .secondary)
                                .id(pending.id)
                        }
                    }.padding(16)
                }
                .onChange(of: messages.count) { _, _ in scrollToEnd(proxy) }
                .onChange(of: pending?.id) { _, _ in scrollToEnd(proxy) }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal) }
            HStack {
                TextField("Message…", text: $draft, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder).disabled(sending)
                Button {
                    Task { await send() }
                } label: { Image(systemName: "arrow.up.circle.fill").font(.title) }
                .accessibilityLabel("Send message")
                .disabled(sending || unmatching || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 2000 || community.uid == nil)
            }.padding(16)
        }
        .navigationTitle(name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Unmatch", role: .destructive) { confirmingUnmatch = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .disabled(sending || unmatching)
            }
            if let otherID = match.otherID(than: community.uid ?? "") {
                ToolbarItem(placement: .topBarTrailing) {
                    MatchedPhotoButton(personID: otherID, name: name, size: 38)
                }
            }
        }
        .confirmationDialog("Unmatch with \(name)?", isPresented: $confirmingUnmatch, titleVisibility: .visible) {
            Button("Unmatch", role: .destructive) {
                Task {
                    unmatching = true
                    defer { unmatching = false }
                    do { try await community.unmatch(match); dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
        } message: {
            Text("Your chat will close and their profile will return to Discover if it’s shared.")
        }
        .task(id: community.uid) {
            while !Task.isCancelled && community.uid != nil {
                await loadMessages()
                do { try await Task.sleep(nanoseconds: 3_000_000_000) } catch { break }
            }
        }
        .onChange(of: community.uid) { _, _ in messages = []; draft = ""; pending = nil }
    }

    // MARK: - Bubble + receipts

    private func bubble(text: String, mine: Bool, time: Date?, receipt: String?, receiptColor: Color) -> some View {
        HStack {
            if mine { Spacer(minLength: 40) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                Text(text).textSelection(.enabled)
                if let time {
                    Text(stamp(time)).font(.caption2).foregroundStyle(.secondary)
                }
                if let receipt {
                    Text(receipt).font(.caption2.weight(.medium)).foregroundStyle(receiptColor)
                }
            }
            .padding(12)
            .background(mine ? InTuneBrand.pink.opacity(0.18) : Color.secondary.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 16))
            if !mine { Spacer(minLength: 40) }
        }
    }

    private func receiptText(for message: CommunityMessage) -> String {
        if let readAt = message.readAt { return "Read " + stamp(readAt) }
        return "Delivered"
    }

    private func stamp(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(date: .abbreviated, time: .shortened)
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        if let id = pending?.id ?? messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
    }

    // MARK: - Loading / sending

    private func loadMessages() async {
        guard let expectedUID = community.uid else { messages = []; return }
        do {
            if let otherID = match.otherID(than: expectedUID) {
                await community.loadMatchedPhoto(for: otherID)
            }
            let loaded = try await community.messages(in: match)
            guard community.uid == expectedUID, !Task.isCancelled else { return }
            messages = loaded; error = nil
            if let pending, loaded.contains(where: { $0.id == pending.id }) { self.pending = nil }
            for message in loaded where message.senderID != expectedUID && message.readAt == nil {
                // Read receipts are optional: older deployed rules deny these updates.
                // Their failure must not turn successful message delivery into an error.
                try? await community.markRead(message, in: match)
            }
        } catch {
            guard community.uid == expectedUID, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    private func send() async {
        sending = true
        defer { sending = false }
        // Reuse the ID on a retry if a response was lost, preventing duplicate deliveries.
        if pendingText != draft { pendingText = draft; pendingMessageID = UUID().uuidString }
        guard let id = pendingMessageID else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        pending = PendingMessage(id: id, text: text, date: pending?.date ?? Date())
        do {
            try await community.send(draft, in: match, messageID: id)
            if !messages.contains(where: { $0.id == id }), let uid = community.uid {
                messages.append(CommunityMessage(id: id, senderID: uid, text: text,
                                                 sentAt: pending?.date ?? Date(), readAt: nil))
            }
            pending = nil
            draft = ""; pendingText = nil; pendingMessageID = nil
            await loadMessages()
            pending = nil
        } catch {
            await loadMessages()
            if messages.contains(where: { $0.id == id }) {
                draft = ""; pendingText = nil; pendingMessageID = nil; pending = nil; self.error = nil
            } else {
                pending?.failed = true
                self.error = error.localizedDescription
            }
        }
    }
}

struct MatchedPhotoButton: View {
    let personID: String
    let name: String
    var size: CGFloat = 52
    @ObservedObject private var community = CommunityStore.shared
    @State private var showingPhoto = false

    var body: some View {
        Button { showingPhoto = true } label: {
            Group {
                if let data = community.profilePhotos[personID], let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "person.crop.circle.fill")
                        .resizable().scaledToFit().foregroundStyle(InTuneBrand.pink.opacity(0.75))
                        .padding(size * 0.08)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(InTuneBrand.pink.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View \(name)’s photo")
        .task(id: personID) { await community.loadMatchedPhoto(for: personID) }
        .sheet(isPresented: $showingPhoto) {
            NavigationStack {
                Group {
                    if let data = community.profilePhotos[personID], let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().padding()
                    } else {
                        ContentUnavailableView("Photo unavailable", systemImage: "person.crop.circle",
                                               description: Text("This match hasn’t shared a photo yet."))
                    }
                }
                .navigationTitle(name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showingPhoto = false } } }
            }
            .presentationDetents([.medium, .large])
        }
    }
}

struct MatchCelebrationView: View {
    let name: String
    @Environment(\.dismiss) private var dismiss
    @State private var animate = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            ZStack {
                Circle().stroke(InTuneBrand.pink.opacity(0.28), lineWidth: 3)
                    .frame(width: animate ? 245 : 150, height: animate ? 245 : 150)
                    .opacity(animate ? 0.12 : 0.8)
                Circle().fill(InTuneBrand.pink.opacity(0.12))
                    .frame(width: 150, height: 150)
                Image(systemName: "heart.fill")
                    .font(.system(size: 78, weight: .bold))
                    .foregroundStyle(InTuneBrand.pink.gradient)
                    .scaleEffect(animate ? 1 : 0.55)
                    .rotationEffect(.degrees(animate ? 0 : -18))
                    .symbolEffect(.bounce, value: animate)
                Image(systemName: "sparkles")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.orange)
                    .offset(x: 68, y: -58)
                    .opacity(animate ? 1 : 0)
            }
            Text("It’s a match!")
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
            Text("You and \(name) are in tune.")
                .font(.title3).foregroundStyle(.secondary)
            Text("Your match is ready in Matches.")
                .font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button("Keep discovering") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(InTuneBrand.pink)
                .controlSize(.large)
                .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(LinearGradient(colors: [InTuneBrand.pink.opacity(0.12), Color(uiColor: .systemBackground)],
                                   startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.58).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
    }
}
