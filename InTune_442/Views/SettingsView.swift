import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "intune.appearance"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsView: View {
    @ObservedObject private var community = CommunityStore.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system.rawValue

    private var selection: AppAppearance { AppAppearance(rawValue: appearance) ?? .system }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account and shared profiles") {
                    NavigationLink("InTune account") { CommunityAccountView() }
                    NavigationLink("Date of birth") { BirthdateSettingsView() }
                }
                Section {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("System follows your iPhone's appearance. Light and Dark apply across InTune and stay selected when you reopen the app.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(InTuneBrand.pink)
        .preferredColorScheme(selection.colorScheme)
    }
}

private struct BirthdateSettingsView: View {
    @Environment(\.localProfile) private var profile
    @Environment(\.changeLocalBirthdate) private var changeBirthdate
    @State private var selected: Date?
    @State private var error: String?

    var body: some View {
        Form {
            if let profile, let birthday = profile.birthday {
                Section {
                    if profile.remainingBirthdateChanges > 0 {
                        DatePicker("Date of birth", selection: Binding(
                            get: { selected ?? birthday },
                            set: { selected = $0; error = nil }
                        ), in: ...LocalProfile.adultCutoff, displayedComponents: .date)
                    } else {
                        LabeledContent("Date of birth", value: birthday.formatted(date: .long, time: .omitted))
                    }
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        if let age = profile.age(at: context.date) {
                            LabeledContent("Current age", value: String(age))
                        }
                    }
                } footer: {
                    Text("\(profile.remainingBirthdateChanges) of 3 changes remaining on this device.")
                }
                if let selected, !LocalProfile.calendar.isDate(selected, inSameDayAs: birthday),
                   profile.remainingBirthdateChanges > 0 {
                    Button("Save birthdate") {
                        do {
                            try changeBirthdate(selected)
                            self.selected = nil
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .navigationTitle("Date of birth")
    }
}
