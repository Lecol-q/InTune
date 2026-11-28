# Firebase handoff for InTune

This is the proposed contract used by the app-side integration. Coordinate changes to collection names, field names, account providers, and rules with the iOS code; do not independently deploy an incompatible schema.

**Status:** The team has created `intune-6ce55` with Email/Password enabled and a default Firestore database (reported by the project owner). The original Firestore rules were deployed with approval on November 3, 2026. Matched-photo rules were tested, deployed with approval on November 28, 2026, and read back to verify exact source equality. See [SETUP-LOG.md](SETUP-LOG.md) for details and remaining live acceptance checks.

## Teammate setup

1. Use the team's **existing shared** Firebase project, `intune-6ce55`, for all five teammates. Firestore and Authentication must belong to this project; do not create another project.
2. Enable Firebase Authentication → Email/Password. Each person creates their own InTune account in the app. This account is separate from Spotify login. Email verification/password reset, account deletion, blocking/reporting, and abuse controls remain launch work, beyond this team prototype.
3. Create a Cloud Firestore **default database**. Do not deploy an open test-mode ruleset.
4. Register an app or obtain the Firebase project's public configuration. Put the project ID and **Web API key** into `InTune_442/CommunityConfig.json`. These identify the Firebase project; never add a service-account private key or admin credential to the iOS app. All teammates need this same config, plus independently allowlisted Spotify accounts for music import.
5. Photos are stored as byte fields only inside `matches/{matchID}/photos/{firebaseUID}`, so they are never included in discoverable profile documents. The app resizes photos to fit Firestore's document limit.
6. From `backend/`, install the locked test dependencies with `npm ci`, then run `npm run test:rules` (Node 22 and Java required). With Homebrew's keg-only Node 22, first run `export PATH="/opt/homebrew/opt/node@22/bin:$PATH"`. The script uses the `demo-intune` emulator project, not production; no Firebase login is required.
7. Future Firestore rules changes require review, emulator tests, and explicit approval before deployment. The current matched-photo rules release is recorded in `SETUP-LOG.md`; the deployment did not modify database documents.
8. Everyone rebuilds the same iOS version, creates their own InTune account, connects Spotify if desired, and explicitly selects **Share my profile**. Signing in alone does not publish a profile.

## Collections

| Path | Fields | Access |
| --- | --- | --- |
| `profiles/{firebaseUID}` | `ownerID`, `name`, integer `age` (18–120), `bio`, `artists` (up to 10 names), `genres` (up to 12 tags), `showcase`, boolean `active` | Only owner writes. Authenticated discovery reads active profiles. Existing match partners can read a hidden profile. No photos, emails, account IDs from Spotify, or tokens in this document. |
| `matches/{matchID}/photos/{firebaseUID}` | JPEG bytes (up to 700 KB) | A match member writes only their own photo. Match members read. Photos do not appear in discoverable profiles. |
| `swipes/{fromUID}/outgoing/{toUID}` | `fromID`, `toID`, `decision` (`like`/`pass`), server `createdAt` | Only sender writes/lists. Sender or target can get that individual swipe. |
| `matches/{sortedUID1}__{sortedUID2}` | `members` (two UIDs), server `createdAt` | Creation requires reciprocal stored likes and active profiles. Only members read. Client uses sorted UID order consistently. |
| `matches/{matchID}/messages/{UUID}` | `senderID`, `text` (1–2,000 characters), server `sentAt` | Only members read/create; sender must equal authenticated UID. No message editing/deletion in this prototype. |

The app uses Firebase Authentication ID tokens with the Firestore REST API so Firestore Security Rules apply. It does not use a service account or bypass rules. Authentication tokens remain in device-only Keychain; passwords are not persisted.

## Match behavior

After a like is saved, the client checks the reciprocal swipe and creates the deterministic match only if both are likes. The database rules enforce the reciprocal-like requirement too. Refresh reconciles existing outgoing likes to recover from interrupted match creation. Simultaneous creation checks for an already-created match. A backend trigger can replace this client orchestration later while preserving the schema and authorization checks.

## Refresh and privacy behavior

Discovery refreshes on entry and with its Refresh button. Matches poll while their screen is active (8 seconds); an open chat polls every 3 seconds. These are polling clients, not Firestore realtime listeners. Reads and network use grow with active chats. The integration is intended for a five-person prototype, not a production-scale messaging service.

Publishing is explicit and includes only the allowlisted pre-match fields. Music changes are sent to the shared profile only when the user chooses Update shared profile. Hide profile excludes it from discovery; existing matches and chats remain. Signing out does not hide a previously shared profile; the UI says so. A locally saved JPEG syncs to a match-private Firestore document once a mutual match exists; the chat header opens the match's photo. Fictional test profiles remain separate, clearly labeled local fixtures and are never inserted into Firebase.

## Two-device acceptance check

- With the same project config, Alice and Bob create separate InTune accounts and publish profiles. Each sees the other, not themselves.
- Alice likes Bob: no chat appears yet. Bob likes Alice: one shared match appears for both after refresh.
- Alice sends a unique message; Bob sees it after the chat refresh. Bob replies; Alice sees it.
- After the mutual match, each user's profile photo appears on the Matches tile and in the chat photo viewer; users outside that match cannot read either photo.
- Eve cannot read either user's private swipe list or the Alice/Bob conversation.
- Hiding Bob removes him from new discovery but preserves Alice's existing chat access.
- Relaunch and sign in to the same account; shared profile, match, and transcript survive.

References: [Firebase Auth REST](https://firebase.google.com/docs/reference/rest/auth), [Firestore REST with Firebase ID tokens](https://firebase.google.com/docs/firestore/use-rest-api), [Security Rules emulator tests](https://firebase.google.com/docs/rules/unit-tests).

## Song-preview compatibility

Card audio previews use the existing `showcase` display string (song title, an em dash separator, and artist names). No new Firestore fields are required. Preview availability is resolved locally from Apple catalog metadata, and does not change which Spotify song was selected or which profile fields are published.
