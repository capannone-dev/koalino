<!-- Koalino's Google Play store listing and Play Console answers (#127), ready to paste. -->

# Google Play listing and console answers

Everything the Play Console asks for when Koalino is first published. The images are in
`fastlane/metadata/android/en-US/images/` (made by `make-store-images.sh`); the bundle comes from
`build-bundle.sh`.

## Store listing (Grow → Store presence → Main store listing)

- **App name** (30 characters at most): `Koalino`
- **Short description** (80 at most):
  `Private meeting notes: record, transcribe and summarize on your own devices`
- **Full description** (4,000 at most, plain text):

```text
Koalino records meetings and turns them into notes on your own devices. Nothing goes to a cloud service unless you choose one.

• Transcription on the phone: Whisper runs on the device, in more than 90 languages, and works offline. A model is included, and larger ones can be downloaded from Settings → Transcription.
• Who said what: Koalino separates the speakers and learns the voices you name, so the next meeting already knows them.
• Notes, photos and files: keep the meeting's notes, pictures and documents with its transcript, and group meetings into projects.
• Sync without a server: pair your phone and computers with a QR code; they sync directly with each other, end-to-end encrypted, and work offline.
• Summaries and chat: optional, with an AI provider you choose, a model on your own computer, or your computer's Claude Code or Codex.
• Encrypted at rest: the database is encrypted with a key kept in the Android Keystore; encrypted backups can go to any folder or cloud you pick.

No accounts, ads, analytics or tracking. Koalino is free software (GNU GPL, version 3 or later); its source code is public.

Recording a meeting records other people: ask for their consent and follow the rules where you are.
```

- **App icon**: `images/icon.png` (512 × 512)
- **Feature graphic**: `images/featureGraphic.png` (1024 × 500)
- **Phone screenshots**: `images/phoneScreenshots/1_record.png` … `4_paired.png`
- **Category**: Productivity. **Tags**: Productivity, Business, Note taking (as offered).
- **Contact email**: `koalino@proton.me`. **Website**: `https://capannone-dev.github.io/koalino/`

## App content (Policy → App content)

- **Privacy policy**: `https://capannone-dev.github.io/koalino/privacy.html`
- **App access**: all functionality is available without special access (no account or login).
- **Ads**: no ads.
- **Content rating** (IARC questionnaire): category *All other app types* (utility,
  productivity). Answer **No** to violence, sexuality, language, controlled substances,
  gambling, user interaction/communication between users, sharing location, and digital
  purchases. Expected result: Everyone / PEGI 3.
- **Target audience**: 18 and over only (it records meetings; it is not designed for children).
  This keeps it outside the Families policy.
- **News app**: no. **Government app**: no. **Financial features**: none. **Health**: none.
- **Data safety**: see below.
- **Foreground service permissions**: `FOREGROUND_SERVICE_MICROPHONE`. Use: *Audio
  recording* (user-initiated). Description: "The user starts a meeting recording; the
  foreground service keeps recording and transcribing while the screen is off or another app is
  open, shows a notification with pause and stop, and ends when the user stops the recording."
  Play also asks for a **video** link (YouTube unlisted or Drive): about 30 seconds showing Record →
  the notification → screen off → back to the app → Stop.

## Data safety form

Koalino's makers receive no data. Data is stored on the device, and it leaves the device only
in three ways: between the user's own paired devices, end-to-end encrypted; to an AI provider
the user connects; and in files the user exports. Play's definitions:

- Transfers between the user's own devices are **end-to-end encrypted** and readable by no one
  else, so they are not "collected" by Play's definition.
- Downloads of models from Hugging Face send no user data.
- Summaries and chat with a provider the user connects send the meeting's text, its attached
  files' text and, for models that read pictures, its photos to that provider. These are the
  items to declare (as declared on 11 December 2026):
  - **Does your app collect or share any of the required user data types?** Yes.
  - **Is all of the user data collected by your app encrypted in transit?** Yes.
  - **Do you provide a way for users to request that their data is deleted?** Yes. The data is on
    the device: deleting meetings or uninstalling removes it. Delete data URL:
    `https://capannone-dev.github.io/koalino/privacy.html#delete`.
  - Data types **Photos and videos → Photos**, **Files and docs** and **App activity → Other
    user-generated content**, each: *Collected*, not shared (sent
    by the user's own action to the provider they chose). Processed ephemerally: no. Required or
    optional: **optional** (summaries and chat are off until the user sets them up). Purpose:
    **App functionality**.
  - Everything else (location, personal info, contacts, audio, identifiers, device IDs, crash
    logs, diagnostics): not collected. Audio is stored and processed on the device only.

## Releases

1. **Play App Signing** (first upload): choose *Use a different key* → *Export and upload a
   key from Java keystore*, so Play signs with the same key as the GitHub APK
   (`~/.android/koalino-release.jks`, SHA-256 `31:A8:1C:63:…:87:45:28`) and people can move
   between the two without reinstalling. The console gives an encryption key and the PEPK tool,
   and the export is made on the build computer without showing the passwords.
2. **Internal testing** first: upload `app-release.aab`, add yourself as a tester, install from
   the Play link and check that a recording is transcribed (this proves the asset pack).
3. **Closed testing**: new personal developer accounts need **12 testers opted in for 14 days in
   a row** before they can apply for production. Add their Google account emails (or a Google
   Group) and send them the opt-in link.
4. **Production**: apply from the dashboard after the 14 days. Each new upload needs a higher
   `versionCode` (the `+N` in `ui/pubspec.yaml`).
