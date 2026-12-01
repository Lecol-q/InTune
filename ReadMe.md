<p align="center">
  <img src="InTune_442/Assets.xcassets/InTuneLogo.imageset/InTuneLogo.png" alt="InTune" width="400">
</p>

# InTune

https://docs.google.com/presentation/d/1srLEbRTQ634qnquVwrXuC3oSz5h6mpTWRTSM0plti-0/edit?usp=sharing
https://console.firebase.google.com/project/intune-6ce55/overview 

**Meet through the music you love.**

InTune is an iPhone dating app that helps people connect through shared music tastes. Users connect Spotify, choose a showcase song, and discover people through their music, age, and biography. A music overlap score explains what two people have in common. When both users like each other, InTune creates a match and opens a conversation.

The app connects real accounts across iPhones through Firebase Authentication and Cloud Firestore.

## Team

- Kamran Eisenberg
- Collin Le
- Luke Murphy
- Iago Light
- Allen Bautista

The project combines music integration and scoring, interface design, profile creation, and Firebase connectivity. 

## Features

- **Account creation and sign-in.** Firebase authenticates users with email and password before they enter the app.
- **Profile setup.** Users enter their name, date of birth, and biography. The app checks that users are at least 18.
- **Spotify connection.** Import up to 10 top artists and 50 top tracks, then select a showcase song.
- **Automatic genre tags.** MusicBrainz and Wikidata provide fallback artist genres when Spotify leaves them blank.
- **Music compatibility.** Compare the music shared by two real accounts and rank discovery profiles by their overlap.
- **Swipe discovery.** Swipe right to like or left to skip. Vertical scrolling lets users read the profile and score details.
- **Mutual matches.** Two reciprocal likes create a match that appears in both accounts.
- **Messaging.** Matched users can send and receive messages across devices.
- **Jukebox matches screen.** Open a conversation through a match's showcase song.
- **Song previews.** Listen to available preview clips and open songs in Spotify.
- **Profile visibility.** Hide a profile from discovery while keeping existing conversations available.
- **Repeatable testing.** Use **Show skipped profiles** to bring skipped people back into Discover on the current device.
- **Appearance settings.** Choose System, Light, or Dark mode.

## User flow

1. Create an InTune account or sign in.
2. Complete the profile form.
3. Open **My music** and connect Spotify.
4. Import music and choose a showcase song.
5. Open **Manage profile** and select **Start discovering** to publish the profile.
6. Browse real profiles in **Discover**, check the music overlap, and like or skip.
7. After a mutual like, open **Matches** and start a conversation.

Once a profile is shared, opening Discover syncs its imported music with Firebase. **Save changes** updates shared profile details. Signing out keeps an already-published profile visible. **Hide profile** removes it from new discovery.

## Music compatibility algorithm

The algorithm compares the fields each person has shared with InTune.

| Signal | Base weight | Comparison |
| --- | ---: | --- |
| Top artists | 50% | Shared artist names, with higher-ranked favorites contributing more |
| Genre tags | 35% | Shared genre tags, with higher-ranked tags contributing more |
| Showcase song | 15% | The same song title and artist receive full overlap for this signal |

For each artist or genre at rank `r`, the algorithm assigns `1 / sqrt(r)`, then normalizes that list to a total weight of 1. It calculates overlap by summing the smaller of the two weights for each shared item.

When all three signals are available, the calculation is:

```text
score = round(100 × (0.50 × artistOverlap
                  + 0.35 × genreOverlap
                  + 0.15 × showcaseOverlap))
```

Names and tags are normalized for capitalization and whitespace. Common genre spellings, such as `hip-hop` and `hip hop`, are treated consistently. Duplicate entries contribute once. Specific genres such as `plugg` and `pluggnb` remain distinct.

If either profile lacks a signal, the algorithm removes that signal and rescales the remaining weights. When there is no comparable music, the app identifies which profile is waiting for music. Sparse comparisons carry a limited-data label.

Profiles with higher scores appear first in Discover. Equal scores use data completeness and then profile ID for a stable order. Discovery excludes the current user, hidden profiles, and people already reviewed. Restoring skipped profiles keeps existing likes and matches intact.

The shared profile currently stores artist names, genre names, and one showcase song. The song portion of the score compares that showcase selection. Imported top tracks also supply the song picker.

The implementation is in [MusicCompatibility.swift](InTune_442/Model/MusicCompatibility.swift). A score describes the overlap in the shared music fields.

## Architecture and technologies

| Component | Technology and role |
| --- | --- |
| iPhone interface | SwiftUI with UIKit integration for authorization, photos, and directional gestures |
| Account authentication | Firebase Authentication through its REST API |
| Shared data | Cloud Firestore through authenticated REST requests |
| Listening preferences | Spotify Web API with authorization code flow and PKCE |
| Genre enrichment | MusicBrainz and Wikidata, with cached metadata |
| Preview audio | Apple iTunes catalog lookup and AVPlayer |
| Local credentials | iOS Keychain |
| Collaboration | Git and GitHub branches |

The iOS app calculates compatibility on the device using the shared profiles it retrieves from Firestore. Spotify login supplies music preferences. Firebase login identifies the InTune account that owns the profile, swipes, and messages.

Matches refresh while the Matches screen is open, and chat checks for new messages every few seconds. Discovery refreshes on entry and through **Refresh people and matches**.

## Database model

| Collection path | Main fields | Purpose |
| --- | --- | --- |
| `profiles/{uid}` | `ownerID`, `name`, `age`, `bio`, `artists`, `genres`, `showcase`, `active` | Shared profile and music summary |
| `swipes/{fromUID}/outgoing/{toUID}` | `fromID`, `toID`, `decision`, `createdAt` | A user's like or pass |
| `matches/{matchID}` | `members`, `createdAt` | A pair of mutually interested users |
| `matches/{matchID}/messages/{messageID}` | `senderID`, `text`, `sentAt` | Messages belonging to a match |

The app creates a consistent match ID by sorting the two user IDs. Firestore rules check reciprocal likes before allowing match creation. The rules restrict profile changes to the owner and message access to the match participants.

Shared profile documents contain the allowed discovery fields. Authentication emails and passwords belong to Firebase Authentication. The active iOS Spotify integration stores its tokens in the device Keychain. Local profile data is separated by InTune account, and Spotify imports are associated with the signed-in account.

## Running the project

### Requirements

- A Mac with Xcode and an iOS 26-compatible SDK.
- An installed iPhone Simulator runtime, or a connected iPhone with development signing configured.
- An internet connection for account access, shared profiles, Spotify import, and preview lookup.
- Access to the team's Firebase project and a Spotify account authorized for the team's developer app.

### Open and run

```bash
git clone https://github.com/Lecol-q/InTune.git
cd InTune
open InTune_442.xcodeproj
```

In Xcode, select the **MyApp** scheme and an **iPhone Simulator** destination, then press **Command-R**. Select an iPhone destination when running the project because the bundled Spotify framework supports iOS. For a physical phone, select your development team in **Signing & Capabilities**.

### Firebase configuration

The app loads the shared Firebase project configuration from:

```text
InTune_442/CommunityConfig.json
```

Its keys are `projectID` and `apiKey`. Everyone testing together must use the same Firebase project. The team project uses Email/Password authentication and a default Firestore database with the repository's security rules.

The iOS Firebase integration uses REST requests. Backend setup and rules-test instructions are in [backend/README.md](backend/README.md), with the earlier setup record in [backend/SETUP-LOG.md](backend/SETUP-LOG.md).

### Spotify configuration

The public client ID and callback are defined in [Constants.swift](InTune_442/Services/Constants.swift). The Spotify developer app must register this exact redirect URI:

```text
intune442://spotify-login-callback
```

The app requests `user-top-read` and imports the `medium_term` listening range. The account used for testing must have access to the team's Spotify developer app. The mobile authorization flow uses PKCE.

## Testing and demonstration

### Two-account test

Two iPhones or two different iPhone Simulator devices can use the same Firebase project.

1. Install the same build on both devices.
2. Sign in with a different InTune account on each.
3. Import Spotify music, choose showcase songs, and publish both profiles.
4. Refresh Discover and confirm that each account sees the other.
5. Check the overlap score and its explanation on both devices.
6. Like each other and confirm that a match appears.
7. Send a message in each direction.
8. Skip a profile, use **Show skipped profiles**, and confirm that it reappears.
9. Sign out and confirm that the app returns to the account screen.

To check the score with controlled data, use the same Spotify account on both devices. Identical shared artist lists, genre lists, and showcase songs should produce **100%**. Changing only one showcase song should produce **85%** when both artist and genre signals remain identical and available.

### Automated checks

The `Tests/` directory contains standalone Swift checks for the compatibility algorithm, Firebase REST behavior, Spotify callback validation, genre enrichment, song previews, and swipe direction. The Firebase-flow checks use an in-memory REST mock.

Run the real-profile compatibility checks from the repository root on a Mac:

```bash
mkdir -p /tmp/intune-checks

xcrun --sdk macosx swiftc \
  -module-cache-path /tmp/intune-checks/modules \
  InTune_442/Model/MusicTaste.swift \
  InTune_442/Model/CommunityModels.swift \
  InTune_442/Model/MusicCompatibility.swift \
  InTune_442/Services/FirebaseCommunityClient.swift \
  InTune_442/Services/CommunityStore.swift \
  Tests/CommunityCompatibilityChecks.swift \
  -o /tmp/intune-checks/compatibility

/tmp/intune-checks/compatibility
```

These checks cover score bounds, symmetry, rank sensitivity, missing music, genre normalization, duplicate handling, showcase identity, discovery ordering, restored skips, music synchronization, profile edits, and sign-out.

The backend also includes Firestore security-rule tests. With Node.js 22 and Java available:

```bash
cd backend
npm ci
npm run test:rules
```

## Project structure

```text
InTune_442.xcodeproj/       Xcode project and MyApp scheme
InTune_442/
  ContentView.swift        Account gate and onboarding
  Model/                   Music, profile, match, and scoring models
  Services/                Firebase, Spotify, genre lookup, and playback
  Views/                   Home, Discover, My music, Matches, and settings
  Assets.xcassets/         InTune logo and visual assets
  CommunityConfig.json     Shared Firebase project configuration
Tests/                     Standalone Swift regression checks
backend/                   Firestore rules, emulator tests, and backend setup
  functions/               Callable Spotify backend functions included in the repository
docs/                      Additional music integration notes
```

## External resources

- [Project repository](https://github.com/Lecol-q/InTune)
- [Spotify Web API](https://developer.spotify.com/documentation/web-api)
- [Firebase Authentication](https://firebase.google.com/docs/auth)
- [Cloud Firestore](https://firebase.google.com/docs/firestore)
- [MusicBrainz API](https://musicbrainz.org/doc/MusicBrainz_API)
- [Wikidata Query Service](https://www.wikidata.org/wiki/Wikidata:SPARQL_query_service)
- [iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/)
