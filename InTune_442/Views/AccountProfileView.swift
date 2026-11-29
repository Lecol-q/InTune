import SwiftUI
import PhotosUI
import ImageIO
import UIKit

struct LocalProfile: Codable, Identifiable {
    let id: UUID
    let name: String
    var birthDate: DateComponents
    var birthdateChanges: Int? = nil
    static let birthdateChangeLimit = 3
    let email: String
    let bio: String
    let photo: Data

    static let calendar = Calendar(identifier: .gregorian)

    static var adultCutoff: Date {
        calendar.date(byAdding: .year, value: -18, to: calendar.startOfDay(for: .now))!
    }

    var birthday: Date? { Self.calendar.date(from: birthDate) }

    var remainingBirthdateChanges: Int { max(0, Self.birthdateChangeLimit - (birthdateChanges ?? 0)) }

    func age(at now: Date = .now) -> Int? {
        let today = Self.calendar.dateComponents([.year, .month, .day], from: now)
        guard let year = birthDate.year, let month = birthDate.month, let day = birthDate.day,
              let currentYear = today.year, let currentMonth = today.month, let currentDay = today.day else { return nil }
        return currentYear - year - ((currentMonth, currentDay) < (month, day) ? 1 : 0)
    }

    mutating func changeBirthdate(to date: Date) throws {
        let components = Self.calendar.dateComponents([.year, .month, .day], from: date)
        if components.year == birthDate.year && components.month == birthDate.month && components.day == birthDate.day { return }
        guard remainingBirthdateChanges > 0 else {
            throw CommunityError(message: "You’ve used all three birthdate changes on this device.")
        }
        var updated = self
        updated.birthDate = components
        guard let age = updated.age(), (18...120).contains(age) else {
            throw CommunityError(message: "Choose a birthdate for an age between 18 and 120.")
        }
        updated.birthdateChanges = (birthdateChanges ?? 0) + 1
        self = updated
    }

    var validationError: String? {
        if name.isEmpty { return "Enter your name." }
        guard let birthday, birthday <= Self.adultCutoff else {
            return "You must be 18 or older to create a profile."
        }
        if bio.isEmpty { return "Write a short bio." }
        if UIImage(data: photo) == nil { return "Choose a profile photo." }
        return nil
    }

    private static func file(for userID: String) -> URL {
        let filename = Data(userID.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "=", with: "")
        return URL.applicationSupportDirectory.appending(path: "profiles", directoryHint: .isDirectory)
            .appending(path: filename + ".json")
    }

    static func load(for userID: String, migratingLegacy: Bool = false) -> Self? {
        guard !userID.isEmpty else { return nil }
        let destination = file(for: userID)
        if let profile = read(destination) { return profile }
        // Only the account already signed in at upgrade may claim the old device profile.
        guard migratingLegacy, !FileManager.default.fileExists(atPath: destination.path),
              !FileManager.default.fileExists(atPath: destination.appendingPathExtension("onboarding-backup").path),
              let legacy = read(URL.applicationSupportDirectory.appending(path: "account-profile.json")) else { return nil }
        let defaults = UserDefaults.standard
        let ownerKey = "intune.legacyProfileOwner"
        if let owner = defaults.string(forKey: ownerKey), owner != userID { return nil }
        defaults.set(userID, forKey: ownerKey)
        do {
            try legacy.persist(for: userID)
            return legacy
        } catch { return nil }
    }

    #if DEBUG
    static func prepareProfileCreation(for userID: String) throws {
        let file = file(for: userID)
        let backup = file.appendingPathExtension("onboarding-backup")
        let files = FileManager.default
        _ = load(for: userID, migratingLegacy: true)
        guard files.fileExists(atPath: file.path) else { return }
        let destination = files.fileExists(atPath: backup.path)
            ? backup.appendingPathExtension(UUID().uuidString)
            : backup
        try files.moveItem(at: file, to: destination)
    }
    #endif

    private static func read(_ file: URL) -> Self? {
        guard let data = try? Data(contentsOf: file),
              let profile = try? JSONDecoder().decode(Self.self, from: data),
              profile.validationError == nil else { return nil }
        return profile
    }

    func persist(for userID: String) throws {
        guard !userID.isEmpty else { throw CocoaError(.fileWriteInvalidFileName) }
        let destination = Self.file(for: userID)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: destination, options: [.atomic, .completeFileProtection])
    }

}

extension EnvironmentValues {
    @Entry var localProfile: LocalProfile? = nil
    @Entry var changeLocalBirthdate: (Date) throws -> Void = { _ in
        throw CocoaError(.fileWriteUnknown)
    }
    @Entry var saveLocalProfile: (LocalProfile) throws -> Void = { _ in
        throw CocoaError(.fileWriteUnknown)
    }
}

struct AccountProfileView: View {
    @Environment(\.localProfile) private var profile
    @Environment(\.saveLocalProfile) private var save
    @State private var editing = false

    var body: some View {
        ScrollView {
            if let profile {
                VStack(spacing: 20) {
                    VStack(spacing: 12) {
                        ProfilePhoto(data: profile.photo, size: 144)
                        Text(profile.name)
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Button {
                            editing = true
                        } label: {
                            Label("Edit profile", systemImage: "pencil")
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(24)
                    .background(InTuneBrand.pink.opacity(0.10), in: .rect(cornerRadius: 24))

                    detailsCard("About me") {
                        Text(profile.bio)
                            .foregroundStyle(.secondary)
                    }
                    detailsCard("Account details") {
                        if let birthday = profile.birthday {
                            LabeledContent("Date of birth", value: birthday.formatted(date: .long, time: .omitted))
                        }
                    }
                }
                .frame(maxWidth: 520)
                .padding(20)
                .frame(maxWidth: .infinity)
                .sheet(isPresented: $editing) {
                    NavigationStack {
                        ProfileForm(profile: profile) { updated in
                            try save(updated)
                            editing = false
                        }
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { editing = false }
                            }
                        }
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailsCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
    }
}

private struct ProfilePhoto: View {
    let data: Data
    let size: CGFloat

    var body: some View {
        if let image = UIImage(data: data) {
            let shape = RoundedRectangle(cornerRadius: size * 0.22)
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(shape)
                .overlay { shape.strokeBorder(InTuneBrand.pink.opacity(0.45), lineWidth: 2) }
                .accessibilityLabel("Profile photo")
        }
    }
}

struct ProfileForm: View {
    let profile: LocalProfile?
    let save: (LocalProfile) throws -> Void

    @State private var name: String
    @State private var birthday: Date
    @State private var confirmedDetails: Bool
    @State private var bio: String
    @State private var photo: Data?
    @State private var selection: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var error: String?

    init(profile: LocalProfile?, save: @escaping (LocalProfile) throws -> Void) {
        self.profile = profile
        self.save = save
        _name = State(initialValue: profile?.name ?? "")
        _birthday = State(initialValue: profile?.birthday ?? LocalProfile.adultCutoff)
        _confirmedDetails = State(initialValue: false)
        _bio = State(initialValue: profile?.bio ?? "")
        _photo = State(initialValue: profile?.photo)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if profile == nil {
                    VStack(spacing: 6) {
                        Image("InTuneMark")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                            .accessibilityHidden(true)
                        InTuneLogoView()
                        Text("Create your profile")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("Tell us a little about yourself to get started.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                }
                card("Account details") {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                    Divider()
                    if let savedBirthday = profile?.birthday {
                        LabeledContent("Date of birth", value: savedBirthday.formatted(date: .long, time: .omitted))
                    } else {
                        DatePicker("Date of birth", selection: $birthday, in: ...LocalProfile.adultCutoff, displayedComponents: .date)
                    }
                }
                card("About you") {
                    TextField("Write a short bio", text: $bio, axis: .vertical)
                        .lineLimit(3...6)
                    Divider()
                    if let photo {
                        ProfilePhoto(data: photo, size: 88)
                    }
                    PhotosPicker(selection: $selection, matching: .images) {
                        Label(photo == nil ? "Choose profile photo" : "Change profile photo",
                              systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    if loadingPhoto { ProgressView("Loading photo…") }
                }
                Toggle("I confirm that the information above is accurate and that I am 18 years of age or older.",
                       isOn: $confirmedDetails)
                    .toggleStyle(ProfileCheckboxStyle())
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Button(action: submit) {
                    Text(profile == nil ? "Create profile" : "Save changes")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .disabled(loadingPhoto)
            }
            .frame(maxWidth: 520)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background {
            LinearGradient(colors: [InTuneBrand.pink.opacity(0.18), Color(uiColor: .systemBackground)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .tint(InTuneBrand.pink)
        .navigationTitle(profile == nil ? "" : "Edit profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(profile == nil ? .hidden : .visible, for: .navigationBar)
        .onChange(of: name) { confirmedDetails = false }
        .onChange(of: birthday) { confirmedDetails = false }
        .onChange(of: bio) { confirmedDetails = false }
        .onChange(of: photo) { confirmedDetails = false }
        .task(id: selection) {
            guard let selection else { return }
            loadingPhoto = true
            error = nil
            do {
                guard let data = try await selection.loadTransferable(type: Data.self),
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1024
                      ] as CFDictionary),
                      let jpeg = UIImage(cgImage: thumbnail).jpegData(compressionQuality: 0.85) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                guard !Task.isCancelled else { return }
                photo = jpeg
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "Could not load that photo. Choose another image."
            }
            loadingPhoto = false
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(InTuneBrand.pink.opacity(0.22))
                .allowsHitTesting(false)
        }
    }

    private func submit() {
        guard confirmedDetails else {
            error = "Check the box to confirm your information and age."
            return
        }
        let updated = LocalProfile(
            id: profile?.id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            birthDate: LocalProfile.calendar.dateComponents([.year, .month, .day], from: birthday),
            email: profile?.email ?? "",
            bio: bio.trimmingCharacters(in: .whitespacesAndNewlines),
            photo: photo ?? Data()
        )
        error = updated.validationError
        guard error == nil else { return }
        do {
            try save(updated)
        } catch {
            self.error = "Could not save your profile. Try again."
        }
    }
}

private struct ProfileCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title2)
                    .foregroundStyle(InTuneBrand.pink)
                    .accessibilityHidden(true)
                configuration.label
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}
