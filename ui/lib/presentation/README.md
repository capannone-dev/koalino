<!-- This directory renders Material 3 recording controls from controller-provided state. -->

# Presentation

`RecordingScreen` observes `RecordingController` and calls its public methods. It has no knowledge
of Rust types, dynamic-library handles, or native status codes.

Meeting attachments (Issue #54):
- **Meeting detail and the desktop list-detail app bar:**
  - Take photos (`TakePhotosButton`, when a camera exists) and Attach files (`AttachFilesButton`)
    act on the meeting being viewed and reload it afterwards.
  - The transcript places each attachment with `buildMeetingTimeline`: a photo shows as a
    picture (tap for full screen), a document as a card, and anything added after the meeting
    under "Added after the meeting".
  - Each segment shows how far it can be trusted (#90, #91): a guessed speaker reads
    `Name (?)`, overlapping speech gets an "Overlapping speech" label, and unclear words are in
    italics in the outline colour.
- **Record screen:** offers Take photos (where a camera exists) and Attach files while
  recording or paused. They act on the meeting Rust reports as active, so what they add lands
  at that point of the transcript; on Linux, Attach files is the only way.
- **`PhotoCaptureScreen`:**
  - the shutter can be pressed again and again;
  - thumbnails of the photos taken so far;
  - Done.

`pairing_invite_dialogs.dart` shows an invite as a QR code and a copyable link, and takes one pasted
from another device (Issue #65). `devices_screen.dart` offers both, and explains why devices on other
networks are not found, depending on whether a relay is set (Issue #66). Settings has the relay and
static peer fields, which apply at once (`NetworkAddressesSection`, Issue #64).

`HomeShell` switches between the Record, Meetings, Voices and Settings destinations (Devices is a page of
Settings, Issue #84), with a bottom
`NavigationBar` below 840 px and a `NavigationRail` above it. `RecordingScreen` adds an optional,
width-capped meeting title field. `MeetingListScreen` renders titles above their date and
duration, and pushes `MeetingDetailScreen` on phones or shows `MeetingDetailView` beside the list
on desktops. The detail view puts the title in a bold `headlineMedium` semantic header
(Issue #36). Below 600 px `MeetingDetailScreen` puts its actions (chat, summary,
speakers, export, camera, attach, project) on a row of their own under the title, scrolling
sideways if needed, because beside the title they slid over the back button (#149).

`confirm_delete_dialog.dart` asks before any irreversible deletion, and `delete_meeting_action.dart`
uses it for the meeting list and detail, reporting a refusal in a snack bar.

A meeting recorded on several devices (#88), such as the laptop and a phone near the other person,
is one meeting: its list row and detail say "Recorded on Laptop + Pixel". The detail's Split
button (`split_meeting_action.dart`) asks first, then lists the other devices' recordings on their
own again, for good.

`new_meeting_dialog.dart` holds `NewMeetingDialog`: the list's **New meeting** button asks for an
optional title, then opens a meeting with no recording, to be filled by writing notes or adding
files (#129).

`developer_settings_screen.dart` (#187) adds the version row at the end of Settings. Seven taps
unlock the Developer entry (a countdown appears for the last four), which lists the app variables
an expert can override, with what is in effect now, the default, and what is saved for the next
start. Flags and choices are picked from chips, other values typed; a refused value keeps the
dialog open with the core's reason. A banner asks for a restart when saved values differ from the
running ones. Reset all clears them; Turn off developer settings clears them and hides the entry.

`speaker_label.dart` (#186) is a transcript segment's speaker label. Double-clicking or
long-pressing it opens a dialog that names that voice, suggesting the saved people as the owner
types. A saved person is renamed in every meeting; an unknown voice is named as in Voices. A name
another saved person has is refused, and the dialog offers to merge the two, after a warning that
it cannot be undone (#188). The label
does nothing for a segment without a voice. After a rename the meeting reloads.

`rename_meeting_dialog.dart` holds `RenameMeetingDialog` and `showRenameMeetingDialog`, shared by
the list's context menu (long-press, right-click, Shift+F10, and a screen-reader action) and the
detail's pencil button. It validates locally, maps Rust failures to plain messages, and confirms
success with a snack bar (Issue #41).

`devices_screen.dart` shows this device, a "Make discoverable" button, incoming requests and
outgoing pairings with their six-digit codes in large type (read out digit by digit by screen
readers), paired devices with a confirmed Remove, and nearby devices with Pair. A nearby device
shows the name it told (only while it is discoverable), with its short peer ID below, or else the
peer ID alone (#121). The pencil on this device opens `rename_device_dialog.dart`
(`RenameDeviceDialog`), which saves the name through `DevicesController.renameDevice` and keeps a
refusal in the dialog. This device and
each paired device show their manifest in one line (`describeCapabilities`, such as
"8 CPU cores · Whisper (on device)"), or "Not connected". A disabled P2P
task shows "Device sync is off" (Issue #43). It opens from Settings (Issue #84).

`app_theme.dart` builds the light and dark Material 3 themes from one indigo seed with
`noteTakerTheme(brightness)`. `NoteTakerApp` sets both and `ThemeMode.system`, so the app follows
the system setting, including changes while it runs. Screens take colours from the theme's
`colorScheme`, so both themes keep their contrast.

`core_startup_gate.dart` (`CoreStartupGate`) shows "Unlocking your notes…" while the core opens,
which may wait on a keychain unlock prompt. On a keychain or storage failure it explains the
problem and offers Retry and Quit, instead of the app. There is no key-file fallback
(`DECISION_LOG.md`).

`app_localization_scope.dart` (`AppLocalizationScope`, Issue #124) sits first in
`MaterialApp.builder`. It points the global `l10n` at the resolved locale's translations and,
when the language changes, rebuilds every element so text read without a `BuildContext`
updates too. Settings → *App language* picks the language (`settings_screen.dart`).

`app_lock_gate.dart` (`AppLockGate`, Android) wraps the navigator through `MaterialApp.builder`,
so pushed screens and dialogs are covered too. While locked it shows "Koalino is locked" with
Unlock; the app's widgets stay mounted but hidden (not painted, tapped, or read by screen
readers), so an active recording and every screen keep their state. It forwards the app being
hidden and shown to `AppLockController`.

`background_pass_tile.dart` (#87) is the phone's "Improve transcripts while Koalino is closed"
tile under the after-meeting pass: it shows whether Koalino is exempt from battery optimisation and
otherwise asks Android once; it re-reads the answer when the app returns to the front.

`transcription_settings_screen.dart` lists the Whisper models by size, with no cloud provider
or key field (#67, #117). On a phone with an AI chip, the NPU switch comes first (#75). The list
shows one row per size (tiny, base, small, medium, large-v3-turbo, the standard multilingual
model unless it may not fit in memory), plus every model on the device or chosen, suggested or
proposed; `splitModelRows` puts the quantized, English-only, older and too-large variants under a
collapsed "More models (N)" (#75). The first row, "Automatic" (the default, #106), names the model it runs here and why,
with a Download button while the suggested model isn't on the device (and a note when it doesn't fit
in the free space, #181); picking a model by hand leaves it, and
the efficient mode switch shows only then. Its Glossary section takes one name or term per line; the message under Save says
it applies from the next recording, and refused text stays in the field to correct. Below it,
"Keep speech for combining" is a menu of days (1 to 60, plus any window set from the CLI or the
web) that `note_taker_set_keep_speech_days` saves (#93). Above it, the "Improve the transcript after
the meeting" switch (on by default) is saved by `note_taker_set_after_meeting_pass` (#87); while it is on, "Model for this pass" offers "Same as for recording" or a model already on the device (`note_taker_set_after_meeting_pass_model`). On a desktop build that can, "Also record the computer's sound" (on by default) is saved by `note_taker_set_computer_sound` (#108); the row is hidden where the core reports it unavailable.

`settings_screen.dart` (`SettingsScreen`) is on every platform (Issue #46). Its diagnostics hold
a Telemetry entry, which pushes the telemetry dashboard as a page (Issue #53; it used to be a
destination), the Log level selector (Error to Trace, Info by default; the core keeps the choice across
restarts) and Export logs (Share logs on Android), which saves or shares the last seven days of
logs. On Android it also holds the App lock switch, which explains why it is unavailable without
a screen lock or before Android 10. `HomeShell` shows Settings as the last destination when given
a builder, which the app always gives. Its last row, About Koalino (`about_tile.dart`, #115), opens
the About dialog: the logo, the version, the GPL-3.0-or-later notice, and View licenses for the
Flutter packages. `KoalinoLogo` (`koalino_logo.dart`, #172) draws Koalino's icon there and at the
top of the desktop navigation rail.

Projects nest (#142): on phones the Projects tab lists top-level projects and each project's page
lists its subprojects, with New subproject and Move to… (`chooseProjectParent` in
`project_dialogs.dart`); on wide windows `projects_screen.dart` shows resizable columns: the
project tree, the chosen project's page, then the chosen meeting or file.

`resizable_pane.dart` (#142) is a desktop column with a draggable right edge (mouse, arrow keys
when focused, double-click for the default); widths are kept in `ui-layout.json` in the app's
support folder. The meeting list uses it, and so do the project columns.
`readable_width.dart` (#142) lets a scroll view fill its pane while its text stays at a readable
width, so the mouse wheel scrolls anywhere across the meeting page and the summary page.
`home_shell.dart` keeps Settings at the bottom of the desktop navigation rail (#142). Since #208 the
app opens on Meetings; the destinations are Meetings, Projects, People (the voice gallery) and
Settings. Record is not a destination: a floating button on phones (over Meetings and People) and
the top of the desktop rail open the recorder as a page, and `HomeShell.openRecorder` lets any
screen inside do the same. While a recording runs, `RecordingBar` names it under every screen,
with Pause or Resume and Stop; tapping it reopens the recorder.

`recordings_widgets.dart` (#140) holds `RecordingsSection` (Settings: Keep meeting recordings,
turned on only after a privacy and space warning, how many are kept, Wipe all recordings with a
confirmation).

`recording_player_bar.dart` (#197) is the meeting page's player for a kept recording, under the
transcript on phones and in the desktop pane: the position slider (seeks when let go), back and
forward 10 seconds, play and pause, the speed (0.75× to 2×), and a button to follow the transcript
again after scrolling away. Its end holds the Share the recording (Android) or Save the recording
(desktops) button the meeting page adds (#199). `meeting_detail_screen.dart` marks the passage being heard, keeps it in
view while following, and gives each passage a Play from here button.

`backup_section.dart` (#167) is Settings' Back up all data and Restore from backup (Android): the
passphrase twice (at least 8 characters) for a backup, a warning before a restore, failures worded
by status, and the restart once a restore is staged.

Its Automatic backups switch (#170) asks the passphrase, then the folder, and runs a first
backup; while on, it shows the folder, the last run and Back up now.

The meeting detail's app bar has Name speakers (`NameSpeakersButton`), which opens the voice
gallery (`voice_gallery_screen.dart`) for that meeting and reloads the meeting on return so the
transcript shows the new names. The desktop two-pane layout shows it once a meeting is selected.
The Voices destination opens the same screen for all meetings, with each voice's meeting and the
Saved people section (Issue #63). The name field's menu picks a saved person, and Rust writes a
clip to a file only when Play is pressed. With two or more saved people, each has Merge into… (#188): pick the
person to keep, confirm, and their passages and voice samples become one person.

Beside it, Export (`ExportMeetingButton`, Issue #48) offers Markdown, PDF, and JSON, shows a
spinner while exporting, and reports the result in a snack bar.

Projects (Issue #85) is the destination between Meetings and Voices:

- `projects_screen.dart` lists projects by name with their counts; New project asks for a name.
- `project_detail_screen.dart` shows a project's meetings and its files, notes and e-mails, with
  Add files, Write a note, Add meetings, Rename and Delete. A meeting opens its usual page;
  removing it from the project keeps the meeting. A file still syncing says so.
- `resource_viewer_screen.dart` shows every resource inside the app: pictures zoomable, Markdown
  through `markdown_view.dart`, PDFs with `pdfrx`, e-mails as headers and plain text (Rust turns
  HTML into text), and text files. Office documents say they can't be shown yet.
- `markdown_view.dart` renders Markdown with the pure-Dart `markdown` parser. Links are inert and
  images show their description, so nothing reaches the network.
- `recording_screen.dart`'s `RecordingErrorCard` (#203) shows a recording error as what went wrong,
  why in plain words, and one button that can fix it: Try again, or Open transcription settings
  when a model is missing or this processor cannot transcribe (core status 8).
- `meeting_time.dart` (#210) words a meeting's time for people, in the device's time zone and the
  app's language: "Today 9:32 AM", "Yesterday …", the weekday this week, "Oct 28 …" this year,
  else the full date. Untitled meetings' stored titles keep their UTC form.
- `meeting_summary_screen.dart` (#95) is a meeting's summary page: the stored summary (Markdown,
  shown with `MarkdownView(embedded: true)`), "Summarize with" a connection, and the meeting's own
  prompt. `MeetingSummaryButton` (the summary icon beside each meeting in the meeting list, a
  project's meetings, and an open meeting's app bar) opens it and spins while a summary is
  written; `showMeetingSummaryMenu` (row long press or right-click) offers Summarize with ▸ each
  connection, the meeting's prompt, and a return to the Settings prompt.
  The page also offers Edit summary, or Write a summary when there is none (#96); a summary
  written by hand reads "Written by you". On a phone, the page and the menu offer "Summarize on
  my computer" (#107): a paired computer writes it with its own connection. The page then shows
  whether the request waits, is being written (with a progress bar) or failed (with the reason
  and Try again), offers Cancel request, and reads the request again every 10 s while it is open.
- `meeting_edit_widgets.dart` (#96) holds the owner's editing tools: `MarkdownEditorScreen`
  (opened by `showMarkdownEditor`, with Edit / Preview and a Save action), `MeetingNotesSection`
  (the Notes section of an open meeting, read again each time a meeting is shown), and
  `EditableSegment`, which opens a dialog to correct a transcript passage on a long press, a
  right-click or the screen reader's "Edit text" action; leaving the text empty removes it.
- `search_screen.dart` (#100) is the search page, opened from the search button of the Meetings
  screen (every meeting), the Projects screen (every project) and a project's page (that
  project). Each result names its meeting or project and where the match is, and marks the
  matched words. A meeting result opens the meeting scrolled to the passage
  (`MeetingDetailScreen.focusStartMs`, which marks it); a file result opens the file
  (`openProjectSearchHit`).
- `photo_gallery.dart` (#144) is `PhotoGallery`, the full-screen viewer of a meeting's photos and
  screenshots: ← / → and the on-screen arrows move between them, Esc closes; on a touch screen a
  sideways swipe turns the page and a swipe up or down closes; with two fingers down the swipes
  stand aside so a pinch zooms. A zoomed photo pans instead. Fingers, pens and touches Flutter
  cannot classify (the Android emulator's) all count as touch; a mouse uses the arrows.
- `clear_file.dart` (#99) is `ClearFile`: it asks for an attachment's clear copy, shows a progress
  indicator meanwhile, then builds the view from the copy's path, or an "unavailable" view. Meeting
  photos (inline and full screen) and project pictures, Markdown, text and PDFs use it.
- `chat_screen.dart` (#97) is the chat page (`openChat`): the kept messages, a question field,
  and under each answer what the model was given, what was left out and which connection
  answered. The places an answer cites are chips under it (#110): a meeting opens at the cited
  moment, a file in its viewer. It opens from the Meetings screen (every note), a meeting (its
  app bar, or the two-pane app bar for the selected meeting) and a project's page. On the phone a
  paired computer answers by default (#107); the "Who answers" menu switches to the phone's own
  AI connection. Any chat can also go on in the owner's own AI app, with the photos and files
  (#126).
- `notes_folder_screen.dart` (#98) is Settings → Notes folder on desktops: the folder (typed or
  chosen with the system dialog), the switch, Sync now, the last round, and the warning that the
  folder is a decrypted copy.
- `assistant_access_screen.dart` (#112) is Settings → AI assistant access on desktops: the switch
  that lets the owner's own assistant read the notes through the read-only MCP server, the warning
  that the assistant may send what it reads to its online model, and, once on, the `claude mcp
  add` line and the `mcpServers` settings, each with a copy button.
- `call_offer_banner.dart` (#111) puts "`<app>` is using the microphone. Record this call?" with
  Not now and Record above every screen on desktops. It shows a snackbar when a call's recording
  stopped because the call ended. `CallWatchSettingsTiles` are the two Settings switches, "Offer
  to record calls" and "Stop when the call ends", shown where the system can tell.
- `ai_settings_screen.dart` (#95) is Settings → AI connections: add (from a preset), edit, test,
  remove and choose the default connection; the summary prompt template with its placeholders;
  the chat prompt with `{{scope}}` (#145; both prompts are shared with paired devices);
  and automatic summaries (#101). Keys are typed in a hidden field and never shown again. On
  desktops it also offers Claude Code and Codex (#105), which need no address or key and show
  whether the tool is installed. On a computer, "Summaries for my other devices" chooses the
  connection that writes the summaries paired phones ask for, or Off (#107). On a computer, Add
  connection first suggests the owner's own plan (#126). "Install Claude Code" and "Install Codex"
  open their install guides. "Skip: use the website" points to the meeting's Use your own AI app…,
  which hands the meeting to claude.ai or chatgpt.com. "Add a connection" opens the form.
- `project_dialogs.dart` holds the name, note and meeting-picker dialogs, and
  `MoveToProjectButton`, which meeting pages show to move a meeting into a project or out.
  `chooseProjectForMeeting` is its chooser, ending in "New project…", which names, creates and
  moves in one step; the meeting list's row menu offers it as "Add to project…" (#94).
- `handoff_widgets.dart` (#114, Android) holds `showHandoffSheet`: Summarize or Chat in the
  installed Claude or ChatGPT app, or in another app through the share sheet. The summary menu
  and the summary page offer it as "Use your own AI app". `showChatHandoffSheet` (#126) offers
  only Chat, for any chat page: a meeting, a project, or every note (the open-in-new icon in its
  app bar). On a
  computer both go through `showHandoffSteps`. It also holds `HandoffReturnListener`,
  which shows "Summary from Claude saved", with Undo, and the hint to copy the answer.
- `pairing_link_listener.dart` (`PairingLinkListener`, Android, #122) asks "Pair with another
  device?" when the camera opened an invite link from another device's QR code. On Pair it opens
  the Devices screen and starts pairing there (`DevicesController.pairWithInvite`), where both
  devices show the code to compare; a refused invite says why. Opening a link never pairs alone.
- `share_to_project.dart` (`IncomingShareListener`, Android) shows "Add the shared file to a
  project" when another app shares files or an e-mail: New project, or one of the projects. It
  sits inside the start-up gate, so a share that launched the app waits for the core. The
  platform's copies are released whether the files were added or the sheet dismissed. While a
  summary hand-off waits (#114), shared text is first offered as 'Save as the summary of
  "<title>"' or 'Add to a project instead'.

**Meeting page layout (#201).** `meeting_detail_screen.dart` lays out a meeting the same way on phones and in the
desktop's second pane: a header with the title, when and how long, languages and devices, and at most three actions
(Ask AI, a chat about the meeting; Share or Export; and More, holding Name speakers, Move to project, Rename, Split and
Delete), then the tabs Summary · Transcript · Notes · Files. The recording player stays docked under every tab. Summary
is `MeetingSummaryScreen(embedded: true)`, which offers Add an AI connection when there is none; Files lists every
photo and document with Take photos and Attach files. The page opens on Summary when the meeting has one, otherwise
(or when opened at a moment, from search or a chat citation) on Transcript.

**Settings layout (#209).** `settings_screen.dart` shows the settings most people change first (app language, default
meeting language, keeping recordings, Devices, AI connections) and an Advanced entry. Advanced opens a page grouped
under `SettingsSectionHeader`s: Transcription (model, where to transcribe, call detection), Storage (backup, notes
folder), AI (assistant access), Privacy (app lock, network addresses) and Developer (telemetry, logs). Empty groups
are left out.

**Transcript tips (#213).** Each transcript passage has a visible Correct button (`correctSegmentAfterAsking` in
`meeting_edit_widgets.dart`, shared with long-press and right-click). `TranscriptTip` explains, once, that grey
italic words are ones the transcription was unsure of and how to correct them; `infrastructure/seen_tips_store.dart`
remembers its dismissal in the data directory (`ui-seen-tips`), reached through `MeetingEditController.tipsStore`.

**Keyboard shortcuts (#215).** `keyboard_shortcuts.dart` has `AppShortcuts`, which binds keys while a page is in front
(single keys never fire while typing in a field), the Ctrl/Cmd+K command palette and the `?` shortcut list. HomeShell
binds Ctrl/Cmd+K, R (record) and ?; the meeting list binds / (search); the meeting player binds Space, J and L.

**Selecting meetings (#216).** "Select" in a meeting row's menu (long-press, right-click) starts a selection: rows get
checkboxes, taps add them, and the app bar moves, exports or deletes them all (`chooseProjectForMeetings`,
`MeetingExportController.exportMeetings`). Back and Escape leave it. Rows have no delete icon: phones swipe a row to
the start, desktops show Delete while the pointer is over a row.

**First run (#202).** `first_run_flow.dart` shows at most three skippable screens on first launch, inside the core
start-up gate: what Koalino does and the privacy promise; the microphone with its reason (Android only, where the
system asks; the same request covers notifications); the default transcription language with the recommended model.
Skipping or finishing records `first-run` in the seen-tips store, so it is never shown again.

**Desktop frame (#223).** `desktop_platform.dart` says whether the app runs on a computer
(`isDesktopPlatform`, from `defaultTargetPlatform` so tests can pick a platform) and whether keys use ⌘
(`usesCommandKey`). `desktop_app_frame.dart` wraps the navigator in `MaterialApp.builder` on computers: Escape
(closes a dialog, then leaves a text field, then closes the page in front), Alt+←, ⌘[, Ctrl+W and the mouse's back
button go back; Ctrl/⌘+Q quits; quitting while recording asks Keep recording / Stop and quit / Cancel
(`AppLifecycleListener.onExitRequested`); the window's background follows the theme. The window itself is the
runner's (`infrastructure/desktop_window_bridge.dart`). On computers the transcript is selectable
(`TranscriptSelectionArea` in `meeting_edit_widgets.dart`) and its right-click menu adds Play from here and Correct.

**Desktop navigation and commands (#224).** `app_commands.dart` is the one table of app commands (record, pause,
palette, the destinations, settings, shortcuts, quit) with their labels, icons and keys (Mod = ⌘ or Ctrl);
`shortcutLabel` writes a key the platform's way and `withShortcut` adds it to a tooltip. HomeShell binds the
table's keys, lists the commands in the ≡ menu at the rail's bottom (Windows, Linux) or the macOS menu bar
(`PlatformMenuBar`), and the shortcuts sheet is generated from it. On computers the rail is always shown (without
labels in a narrow window) and each destination has its own `Navigator`, so pages open beside the rail;
`HomeShell.openPage` opens one there, `HomeShell.goTo` switches destination, and `contentNavigatorKey` lets Back
close them wherever the focus is. Choosing the destination on screen again closes its pages. The palette also finds
meetings and projects (`paletteSearch`). `focus_ring.dart` outlines the focused control while the keyboard is in use.

**Desktop meetings (#225).** On computers the list pane is `desktop_meeting_list.dart`: a header with an instant
title filter (Ctrl/⌘+F or `/`; Enter searches the transcripts through `SearchScreen.initialQuery`), New meeting and
a ⋯ menu (search, chat, reload / F5); date groups from `meeting_groups.dart`; compact rows whose ⋯ button (under the
pointer) opens the row menu of `meeting_list_screen.dart`. The list has the keyboard: ↑ ↓ Home End PgUp PgDn move the
meeting shown, Enter opens it (or moves into it beside the list), Delete asks then deletes, F2 renames, Ctrl/⌘+A,
Ctrl/⌘-click and Shift-click choose several. The newest meeting is shown at once beside the list. The meeting page
(`meeting_detail_screen.dart`) has a compact header whose title is renamed in place (`EditableMeetingTitle` in
`rename_meeting_dialog.dart`: double-click or F2), tabs lined up on the left, and from `sidePanelBreakpoint` (1100)
Summary, Notes and Files in a resizable side panel (`ResizablePane.handleAtStart`). `transcript_find.dart` is the
Ctrl/⌘+F find bar (F3 / ⌘G next, Shift for previous); `hover_reveal.dart` shows a passage's play and correct buttons
under the pointer or the focus; photos in the transcript are thumbnails.

**Desktop recorder (#226).** On computers `HomeShell` takes `DesktopRecorderParts` and uses `desktop_recorder.dart`
instead of the recorder page: Record (rail button, Ctrl/⌘+Shift+R, R, the tray) opens `RecordStartPopover` beside
the button (title typed at once, language, Start; Enter starts, Escape closes); a recording shows as
`RecordingStrip` under the content (state, time, title, `LevelMeter` from `level_meter.dart`, Pause/Resume, Stop,
Attach, Mark), which opens `RecordingSidePanel` (resizable: live transcript and a notes field whose lines are added
to the meeting's notes as `**12:41** text`). Ctrl/⌘+Shift+S stops (asking after 10 s), Ctrl/⌘+Shift+M adds
`★ **12:41**` to the notes. Phones keep `recording_screen.dart`.

**Desktop settings, People and notes (#227).** On computers `SettingsScreen` shows `DesktopSettings`
(`desktop_settings.dart`): categories (General, Recording, Transcription, Devices, AI connections, AI assistant
access, Notes folder, Privacy, Diagnostics) beside their content, which is left-aligned and at most 720 px wide; a
one-page category shows its page in place; the search matches category labels and the words of their settings.
`voice_gallery_screen.dart` lists single unknown voices as table rows (play · voice · meeting · name · delete), where
Enter assigns and the next row's name takes the keyboard. `inline_notes_editor.dart` edits a meeting's notes in the
Notes panel (autosave after 800 ms, on blur and Ctrl/⌘+S; Escape leaves; Enter continues lists through
`continueMarkdownList`); the Markdown editor page asks before discarding changes and saves with Ctrl/⌘+S.

**Desktop look, colours and drops (#228).** `app_theme.dart` gives computers neutral surfaces with the seed colour
for accents, 6 px corners, compact density and fading pages; the seed is Koalino purple or the system's accent
(`AppPaletteController`), chosen with `palette_choice.dart` on the first-run Colours page and in Settings → General.
`file_drop_zone.dart` (`desktop_drop`) attaches files dropped on a meeting and adds files dropped on a project, with a
dashed highlight saying what dropping does.

**Polish (#229).** On Windows and Linux the rail ends with one gear button whose menu holds Settings, the command
palette, the shortcuts, About and Quit (macOS keeps a plain Settings button; its menu bar has the rest). Meetings
without a recording show no "0:00". People's single voices are dense table rows whose Assign lights up once a name
is typed; groups play with the same ▶ icons. Projects refresh with F5 on computers. An empty summary is one block:
heading, the AI button and Write a summary side by side, then the quieter options.

**Theme and second polish pass (#230).** `ThemeModeChoice` (`palette_choice.dart`) picks Light, Dark or the system's
theme, beside the palette, in Settings → General and on the first-run Colours page; the runners give their title bars
the light or dark style of the surface colour Dart sends. `quiet_hint.dart` draws one-time hints on computers as an
outlined line with their buttons beside the text. The empty chat on computers shows a heading and questions to start
with (`chatSuggestionsKey`).
