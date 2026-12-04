// Starts the Flutter client with presentation state connected only to the Rust FFI bridges.

import 'dart:async';
import 'dart:io';
import 'dart:ui' show AppExitType;

import 'package:audioplayers/audioplayers.dart';
// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:note_taker_ui/infrastructure/seen_tips_store.dart';
import 'package:note_taker_ui/presentation/first_run_flow.dart';
import 'package:note_taker_ui/presentation/resizable_pane.dart';
import 'package:note_taker_ui/infrastructure/microphone_hearing.dart';
import 'package:note_taker_ui/infrastructure/recordings_bridge.dart';
import 'package:note_taker_ui/controllers/call_watch_controller.dart';
import 'package:note_taker_ui/controllers/meeting_edit_controller.dart';
import 'package:note_taker_ui/controllers/summaries_controller.dart';
import 'package:note_taker_ui/controllers/summary_export_controller.dart';
import 'package:note_taker_ui/infrastructure/search_bridge.dart';
import 'package:note_taker_ui/infrastructure/chat_bridge.dart';
import 'package:note_taker_ui/infrastructure/llm_bridge.dart';
import 'package:note_taker_ui/infrastructure/android_call_signals.dart';
import 'package:note_taker_ui/infrastructure/call_notifier.dart';
import 'package:note_taker_ui/infrastructure/call_watch_bridge.dart';
import 'package:note_taker_ui/infrastructure/assistant_access_bridge.dart';
import 'package:note_taker_ui/infrastructure/notes_folder_bridge.dart';
import 'package:note_taker_ui/controllers/app_lock_controller.dart';
import 'package:note_taker_ui/controllers/automatic_model_fetcher.dart';
import 'package:note_taker_ui/infrastructure/network_state.dart';
import 'package:note_taker_ui/controllers/core_startup_controller.dart';
import 'package:note_taker_ui/controllers/devices_controller.dart';
import 'package:note_taker_ui/controllers/live_transcript_controller.dart';
import 'package:note_taker_ui/controllers/log_settings_controller.dart';
import 'package:note_taker_ui/controllers/meeting_attachments_controller.dart';
import 'package:note_taker_ui/controllers/meeting_list_controller.dart';
import 'package:note_taker_ui/controllers/network_settings_controller.dart';
import 'package:note_taker_ui/controllers/photo_capture_controller.dart';
import 'package:note_taker_ui/controllers/projects_controller.dart';
import 'package:note_taker_ui/controllers/recording_controller.dart';
import 'package:note_taker_ui/controllers/transcription_language_controller.dart';
import 'package:note_taker_ui/controllers/transcription_route_controller.dart';
import 'package:note_taker_ui/controllers/telemetry_dashboard_controller.dart';
import 'package:note_taker_ui/controllers/voice_gallery_controller.dart';
import 'package:note_taker_ui/infrastructure/app_configuration.dart';
import 'package:note_taker_ui/infrastructure/backup_bridge.dart';
import 'package:note_taker_ui/infrastructure/app_lock_bridge.dart';
import 'package:note_taker_ui/infrastructure/desktop_handoff.dart';
import 'package:note_taker_ui/infrastructure/handoff_bridge.dart';
import 'package:note_taker_ui/infrastructure/host_key.dart';
import 'package:note_taker_ui/infrastructure/incoming_share_bridge.dart';
import 'package:note_taker_ui/infrastructure/pairing_link_bridge.dart';
import 'package:note_taker_ui/infrastructure/language_bridge.dart';
import 'package:note_taker_ui/infrastructure/log_bridge.dart';
import 'package:note_taker_ui/infrastructure/meeting_attachment_bridge.dart';
import 'package:note_taker_ui/controllers/developer_settings_controller.dart';
import 'package:note_taker_ui/infrastructure/developer_settings_bridge.dart';
import 'package:note_taker_ui/infrastructure/meeting_bridge.dart';
import 'package:note_taker_ui/infrastructure/speaker_rename_bridge.dart';
import 'package:note_taker_ui/infrastructure/p2p_bridge.dart';
import 'package:note_taker_ui/infrastructure/photo_camera.dart';
import 'package:note_taker_ui/infrastructure/project_bridge.dart';
import 'package:note_taker_ui/controllers/handoff_controller.dart';
import 'package:note_taker_ui/controllers/meeting_export_controller.dart';
import 'package:note_taker_ui/infrastructure/export_bridge.dart';
import 'package:note_taker_ui/infrastructure/microphone_permission.dart';
import 'package:note_taker_ui/infrastructure/recording_bridge.dart';
import 'package:note_taker_ui/infrastructure/recording_notifier.dart';
import 'package:note_taker_ui/infrastructure/telemetry_bridge.dart';
import 'package:note_taker_ui/infrastructure/transcription_settings_bridge.dart';
import 'package:note_taker_ui/infrastructure/voice_gallery_bridge.dart';
import 'package:note_taker_ui/presentation/app_lock_gate.dart';
import 'package:note_taker_ui/presentation/app_theme.dart';
import 'package:note_taker_ui/infrastructure/desktop_window_bridge.dart';
import 'package:note_taker_ui/presentation/desktop_app_frame.dart';
import 'package:note_taker_ui/presentation/app_commands.dart';
import 'package:note_taker_ui/presentation/keyboard_shortcuts.dart'
    show PaletteCommand;
import 'package:note_taker_ui/presentation/handoff_widgets.dart';
import 'package:note_taker_ui/presentation/core_startup_gate.dart';
import 'package:note_taker_ui/presentation/devices_screen.dart';
import 'package:note_taker_ui/presentation/pairing_link_listener.dart';
import 'package:note_taker_ui/presentation/call_offer_banner.dart';
import 'package:note_taker_ui/presentation/home_shell.dart';
import 'package:note_taker_ui/presentation/desktop_recorder.dart';
import 'package:note_taker_ui/controllers/desktop_presence_controller.dart';
import 'package:note_taker_ui/infrastructure/input_level.dart';
import 'package:note_taker_ui/presentation/meeting_detail_screen.dart';
import 'package:note_taker_ui/presentation/meeting_list_screen.dart';
import 'package:note_taker_ui/presentation/photo_capture_screen.dart';
import 'package:note_taker_ui/presentation/projects_screen.dart';
import 'package:note_taker_ui/presentation/recording_screen.dart';
import 'package:note_taker_ui/presentation/settings_screen.dart';
import 'package:note_taker_ui/presentation/share_to_project.dart';
import 'package:note_taker_ui/presentation/telemetry_dashboard_screen.dart';
import 'package:note_taker_ui/presentation/voice_gallery_screen.dart';
import 'package:note_taker_ui/l10n/l10n.dart';
import 'package:note_taker_ui/controllers/app_language_controller.dart';
import 'package:note_taker_ui/controllers/app_palette_controller.dart';
import 'package:note_taker_ui/infrastructure/app_palette_store.dart';
import 'package:note_taker_ui/infrastructure/app_language_store.dart';
import 'package:note_taker_ui/presentation/app_localization_scope.dart';

/// Configures the Rust core, then starts the Material 3 application over the Rust bridges.
///
/// Inputs: The platform's application-support directory, from `configureCore`.
/// Outputs: None; Flutter owns the process event loop after this function returns.
/// Side effects: Creates the app's data directory, opens the Rust shared library, stores its
/// settings before any other native call, renders the application window, then opens the
/// runtime (database, encryption key, and device sync) on a background isolate. The screens stay
/// hidden behind `CoreStartupGate` until it is open.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A non-zero status leaves the core on its defaults; the screens then report their own errors.
  await configureCore();
  final RustRecordingBridge recordingBridge = RustRecordingBridge();
  final RecordingController recordingController = RecordingController(
    recordingBridge: recordingBridge,
    microphonePermission: platformMicrophonePermission(),
    recordingNotifier: platformRecordingNotifier(),
    // Android feeds a recording silence while a call holds the microphone (#111).
    microphoneSilenced:
        Platform.isAndroid ? const AndroidCallSignals().silenced : null,
    // A muted, turned-off or blocked microphone gives only silence; the core notices.
    microphoneHearing: readMicrophoneHearing,
  );
  // Lives as long as the app, so a choice survives switching destinations.
  final TranscriptionLanguageController languageController =
      TranscriptionLanguageController(
    languageBridge: const RustLanguageBridge(),
    recordingController: recordingController,
  );
  unawaited(languageController.load());
  // Lives as long as the recording, so the transcript keeps growing on any destination.
  final LiveTranscriptController liveTranscriptController =
      LiveTranscriptController(
    recordingController: recordingController,
    recordingBridge: recordingBridge,
    meetingBridge: const RustMeetingBridge(),
  );
  // Desktops notice calls and offer to record them (#111). The phone does not: Android gives
  // the call the microphone and Koalino silence.
  final CallWatchController? callWatchController =
      offersToRecordCalls(Platform.operatingSystem)
          ? CallWatchController(
              bridge: const CallWatchBridge(),
              recordingController: recordingController,
              notifier: platformCallNotifier(),
            )
          : null;
  final CoreStartupController coreStartupController = CoreStartupController(
    // Android keeps the key in the Keystore and Kotlin hands it to Rust over JNI first;
    // desktops reach their keychain from Rust.
    startCore: () => startCoreWithHostKey(
      provideHostKey: Platform.isAndroid
          ? () async => const AndroidKeyVault()
              .provideEncryptionKey(await appKeyDirectory())
          : null,
      startCore: startCore,
    ),
  );
  // Android only: the lock covers the UI; the core starts underneath it either way.
  final AppLockController? appLockController = Platform.isAndroid
      ? AppLockController(appLockBridge: const AndroidAppLockBridge())
      : null;
  // Read before the first frame, so the app opens in the chosen language (#124).
  final AppLanguageController appLanguageController =
      AppLanguageController(store: const FileAppLanguageStore());
  await appLanguageController.load();
  // Desktop column widths the owner dragged survive restarts (#142); phones have no columns.
  if (!Platform.isAndroid) {
    try {
      paneWidthStore = FilePaneWidthStore(File(
          '${(await getApplicationSupportDirectory()).path}/ui-layout.json'));
    } on Object {
      // Widths then last until the app closes.
    }
  }
  // The desktop runner's window and the commands it was launched with, such as `--record` (#223).
  final DesktopWindow desktopWindow =
      Platform.isLinux || Platform.isWindows || Platform.isMacOS
          ? ChannelDesktopWindow()
          : const NoDesktopWindow();
  unawaited(desktopWindow.start());
  // Koalino purple or the system's accent colour (#228), read before the first frame.
  final AppPaletteController appPaletteController = AppPaletteController(
      store: const FileAppPaletteStore(),
      themeStore: const FileAppPaletteStore(fileName: 'ui-theme'),
      readAccent: desktopWindow.systemAccent);
  await appPaletteController.load();
  // The tray icon and keeping the computer awake while recording (#226).
  final DesktopPresenceController? desktopPresence =
      desktopWindow is ChannelDesktopWindow
          ? (DesktopPresenceController(
              window: desktopWindow, recording: recordingController)
            ..start())
          : null;
  runApp(NoteTakerApp(
    recordingController: recordingController,
    desktopWindow: desktopWindow,
    trayMissing: desktopPresence?.trayMissing,
    appLanguageController: appLanguageController,
    appPaletteController: appPaletteController,
    liveTranscriptController: liveTranscriptController,
    activeMeetingId: recordingBridge.activeMeetingId,
    coreStartupController: coreStartupController,
    appLockController: appLockController,
    languageController: languageController,
    incomingShareBridge: platformIncomingShareBridge(),
    pairingLinkBridge: Platform.isAndroid ? platformPairingLinkBridge() : null,
    callWatchController: callWatchController,
    // First launch only (#202); the microphone screen only where the system asks (Android).
    firstRunStore: const FileSeenTipsStore(),
    firstRunMicrophonePermission:
        Platform.isAndroid ? const AndroidMicrophonePermission() : null,
  ));
  unawaited(appLockController?.initialize());
  if (_handoffController case final HandoffController handoff) {
    handoff.attach();
    unawaited(handoff.loadApps());
    // Plain copies of an earlier hand-off's meeting are not kept across runs (#114).
    unawaited(_handoffPlatform.handoffDirectory().then(clearHandoffFolder));
  }
  // Starts after the first frame, so the waiting message shows during a keychain prompt. Once the
  // core is open, Automatic's model is fetched by itself when it is due (#189), and checked again
  // whenever the app returns, for example after reaching Wi-Fi.
  unawaited(coreStartupController.start().then((_) => _modelFetcher.check()));
  // The binding keeps the listener for the app's lifetime.
  AppLifecycleListener(onResume: () => unawaited(_modelFetcher.check()));
  unawaited(callWatchController?.start());
}

/// Downloads Automatic's model by itself (#189); lives as long as the app.
final AutomaticModelFetcher _modelFetcher = AutomaticModelFetcher(
  bridge: const RustTranscriptionSettingsBridge(),
  network: const PlatformNetworkState(),
);

/// Configures the application-wide Material 3 light and dark themes and the adaptive navigation shell.
final class NoteTakerApp extends StatelessWidget {
  /// Creates the root app with a controller supplied by the composition root.
  ///
  /// Inputs: `recordingController` is retained by the app for its lifetime, so an active
  /// recording survives switching destinations. `coreStartupController`, when given, holds the
  /// screens back until the Rust core is open (tests that fake every bridge omit it).
  /// `liveTranscriptController`, when given, shows the transcript growing on the Record screen;
  /// `activeMeetingId` adds Take photos there on platforms with a camera.
  /// `appLockController`, when given (Android), covers every screen while the app is locked
  /// and adds the App lock switch to Settings. `languageController`, when given, adds the language
  /// selector to the Record screen and the default language to Settings.
  /// `incomingShareBridge`, when given (Android), offers files shared from other apps to a
  /// project once the core is open (Issue #85). `callWatchController`, when given (desktops),
  /// offers to record a call above every screen and adds its switches to Settings (#111).
  /// `pairingLinkBridge`, when given (Android), offers to pair with the device whose invite QR
  /// code the camera opened in the app (#122). `appLanguageController`, when given, picks the
  /// app's language and adds Language to Settings (#124); without it the app follows the system.
  /// Outputs: A configured Material application.
  /// Side effects: None.
  const NoteTakerApp({
    required this.recordingController,
    this.liveTranscriptController,
    this.activeMeetingId,
    this.coreStartupController,
    this.appLockController,
    this.languageController,
    this.incomingShareBridge,
    this.pairingLinkBridge,
    this.callWatchController,
    this.appLanguageController,
    this.appPaletteController,
    this.firstRunStore,
    this.firstRunMicrophonePermission,
    this.desktopWindow = const NoDesktopWindow(),
    this.trayMissing,
    super.key,
  });

  final RecordingController recordingController;

  /// The desktop window (#223): Back and Quit keys, the quit-while-recording question, and
  /// commands such as a second launch's `--record`. Phones and tests use `NoDesktopWindow`.
  final DesktopWindow desktopWindow;

  /// `true` once the desktop is known to show no tray icon (#226), for GNOME's hint.
  final ValueListenable<bool>? trayMissing;

  /// Remembers the first-run flow (#202); without it (tests) the flow is not shown.
  final SeenTipsStore? firstRunStore;

  /// Adds the first-run microphone screen, where the system asks at run time.
  final MicrophonePermission? firstRunMicrophonePermission;

  /// The app's language (#124), when given.
  final AppLanguageController? appLanguageController;

  /// Koalino purple or the system's accent colour (#228), when given.
  final AppPaletteController? appPaletteController;
  final TranscriptionLanguageController? languageController;
  final LiveTranscriptController? liveTranscriptController;

  /// Reads the meeting being recorded, for Take photos on the Record screen (Issue #54).
  final Future<String?> Function()? activeMeetingId;
  final CoreStartupController? coreStartupController;
  final AppLockController? appLockController;
  final IncomingShareBridge? incomingShareBridge;

  /// Offers pairing from invite links the camera opened (#122), when given.
  final PairingLinkBridge? pairingLinkBridge;

  /// Offers to record calls on desktops (#111), when given.
  final CallWatchController? callWatchController;

  /// Builds the root Material 3 application.
  ///
  /// Inputs: `context` supplies inherited Flutter configuration.
  /// Outputs: The root `MaterialApp` widget.
  /// Side effects: None.
  @override
  Widget build(BuildContext context) {
    final Widget homeShell = HomeShell(
      recordingScreenBuilder: (BuildContext context) => RecordingScreen(
        recordingController: recordingController,
        languageController: languageController,
        liveTranscriptController: liveTranscriptController,
        photoScreenBuilder: _photoScreenBuilder,
        attachmentsController: _recordingAttachmentsController,
        activeMeetingId: activeMeetingId,
        // Tests that build the app without the core omit the start-up controller.
        modelFetcher: coreStartupController == null ? null : _modelFetcher,
        // A start that failed for want of a model opens these settings (#203).
        transcriptionSettingsBuilder: coreStartupController == null
            ? null
            : (BuildContext context) => TranscriptionSettingsPage(
                  bridge: const RustTranscriptionSettingsBridge(),
                  languageCode: languageController?.defaultLanguage ?? 'auto',
                ),
      ),
      meetingsScreenBuilder: (BuildContext context) =>
          const _MeetingsDestination(),
      // A recording in progress shows as a bar on every screen (#208).
      recordingController: recordingController,
      // Computers record from a popover and a strip with a side panel (#226).
      desktopRecorder: DesktopRecorderParts(
        languageController: languageController,
        liveTranscriptController: liveTranscriptController,
        modelFetcher: coreStartupController == null ? null : _modelFetcher,
        editController:
            coreStartupController == null ? null : _meetingEditController,
        activeMeetingId: activeMeetingId,
        attachmentsController: _recordingAttachmentsController,
        trayMissing: trayMissing,
        // Tests that build the app without the core read no level.
        readLevel: coreStartupController == null ? () => -1 : readInputLevel,
      ),
      desktopCommands: desktopWindow.commands,
      // Ctrl/Cmd+K also finds meetings and projects by name (#224).
      paletteSearch: coreStartupController == null ? null : _paletteSearch,
      voicesScreenBuilder: (BuildContext context) =>
          const _VoiceGalleryDestination(),
      projectsScreenBuilder: (BuildContext context) => ProjectsScreen(
        controller: _projectsController,
        meetingScreenBuilder: (BuildContext context, String meetingId) =>
            _MeetingsDestination(openMeetingId: meetingId),
        summariesController: _summariesController,
        searchBridge: const SearchBridge(),
        chatBridge: _chatBridge,
        meetingMomentBuilder:
            (BuildContext context, String meetingId, int? startTimeMs) =>
                _MeetingsDestination(
                    openMeetingId: meetingId, openAtMs: startTimeMs),
      ),
      settingsScreenBuilder: (BuildContext context) => _SettingsDestination(
        appLanguageController: appLanguageController,
        paletteController: appPaletteController,
        appLockController: appLockController,
        languageController: languageController,
        callWatchController: callWatchController,
      ),
    );
    final IncomingShareBridge? shareBridge = incomingShareBridge;
    final HandoffController? handoff = _handoffController;
    final Widget withHandoff = handoff == null
        ? homeShell
        : HandoffReturnListener(controller: handoff, child: homeShell);
    // Inside the startup gate, so a share waits until the core can store it.
    final Widget shell = shareBridge == null
        ? withHandoff
        : IncomingShareListener(
            shareBridge: shareBridge,
            projectsController: _projectsController,
            handoffController: handoff,
            child: withHandoff,
          );
    final PairingLinkBridge? linkBridge = pairingLinkBridge;
    // Inside the startup gate, so pairing starts once the core runs.
    final Widget linked = linkBridge == null
        ? shell
        : PairingLinkListener(
            linkBridge: linkBridge,
            devicesController: () =>
                DevicesController(p2pBridge: const RustP2pBridge()),
            child: shell,
          );
    final CallWatchController? callWatch = callWatchController;
    // Inside the startup gate, so Record works once the offer can be seen.
    final Widget offered = callWatch == null
        ? linked
        : CallOfferBanner(controller: callWatch, child: linked);
    final CoreStartupController? startup = coreStartupController;
    final AppLockController? appLock = appLockController;
    // Inside the startup gate, so the default language can be stored in the core.
    final SeenTipsStore? firstRun = firstRunStore;
    final Widget introduced = firstRun == null
        ? offered
        : FirstRunFlow(
            store: firstRun,
            microphonePermission: firstRunMicrophonePermission,
            languageController: languageController,
            paletteController: appPaletteController,
            modelSettingsBuilder: (BuildContext context) =>
                TranscriptionSettingsPage(
              bridge: const RustTranscriptionSettingsBridge(),
              languageCode: languageController?.defaultLanguage ?? 'auto',
            ),
            child: offered,
          );
    final Widget home = startup == null
        ? introduced
        : CoreStartupGate(
            controller: startup, onQuit: _quit, child: introduced);
    final AppLanguageController? language = appLanguageController;
    final AppPaletteController? palette = appPaletteController;
    Widget app(Locale? locale, Color seed, ThemeMode themeMode) => MaterialApp(
          title: 'Koalino',
          navigatorKey: _rootNavigatorKey,
          theme: noteTakerTheme(Brightness.light, seed: seed),
          darkTheme: noteTakerTheme(Brightness.dark, seed: seed),
          // Light, dark, or the system's setting, followed as it changes (#230).
          themeMode: themeMode,
          // The app's text and the Material widgets' own, in the owner's or the system's
          // language (#124); Arabic lays the screens out right to left.
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          // Wraps the navigator, so pushed screens and dialogs are covered as well.
          builder: (BuildContext context, Widget? navigator) =>
              AppLocalizationScope(
            child: DesktopAppFrame(
              navigatorKey: _rootNavigatorKey,
              recordingController: recordingController,
              desktopWindow: desktopWindow,
              child: appLock == null
                  ? navigator!
                  : AppLockGate(controller: appLock, child: navigator!),
            ),
          ),
          home: home,
        );
    // The language or the palette changing rebuilds the app in place.
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[language, palette]),
      builder: (BuildContext context, Widget? child) => app(
          language?.locale,
          palette?.seed ?? noteTakerSeedColor,
          palette?.themeMode ?? ThemeMode.system),
    );
  }
}

/// Finds meetings and projects whose names contain `query`, for the command palette (#224). A
/// meeting opens beside the rail on computers; a project opens in Projects.
///
/// Inputs: A context inside the shell and the typed text. Outputs: At most eight meetings (newest
/// first) and five projects. Side effects: Reads the meeting list from the core.
Future<List<PaletteCommand>> _paletteSearch(
    BuildContext shellContext, String query) async {
  final String needle = query.toLowerCase();
  List<MeetingSummary> meetings;
  try {
    meetings = await const RustMeetingBridge().getMeetings();
  } on Object {
    meetings = const <MeetingSummary>[];
  }
  return <PaletteCommand>[
    for (final MeetingSummary meeting in meetings
        .where((MeetingSummary m) => m.title.toLowerCase().contains(needle))
        .take(8))
      (
        icon: Icons.event_note_outlined,
        label: meeting.title,
        shortcut: null,
        run: () {
          if (shellContext.mounted) {
            unawaited(HomeShell.openPage(
                shellContext,
                (BuildContext context) =>
                    _MeetingsDestination(openMeetingId: meeting.meetingId)));
          }
        },
      ),
    for (final ProjectSummary project in _projectsController.projects
        .where((ProjectSummary p) => p.name.toLowerCase().contains(needle))
        .take(5))
      (
        icon: Icons.folder_outlined,
        label: project.name,
        shortcut: null,
        run: () {
          if (shellContext.mounted) {
            HomeShell.goTo(shellContext, AppCommand.projects);
            unawaited(_projectsController.openProject(project.projectId));
          }
        },
      ),
  ];
}

/// The root navigator, for the desktop frame's Back key and its dialogs (#223).
final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>();

/// Closes the app: Android finishes the activity; desktops exit the process.
void _quit() {
  if (Platform.isAndroid) {
    unawaited(SystemNavigator.pop());
  } else {
    unawaited(ServicesBinding.instance.exitApplication(AppExitType.required));
  }
}

/// Owns a meeting controller for as long as the Meetings destination is shown, or one meeting's
/// page opened from a project (`openMeetingId`).
final class _MeetingsDestination extends StatefulWidget {
  const _MeetingsDestination({this.openMeetingId, this.openAtMs});

  /// The meeting to show alone, or `null` for the meeting list.
  final String? openMeetingId;

  /// The transcript passage to scroll `openMeetingId` to, such as a search result (#100).
  final int? openAtMs;

  @override
  State<_MeetingsDestination> createState() => _MeetingsDestinationState();
}

/// Creates and disposes the destination's controller.
final class _MeetingsDestinationState extends State<_MeetingsDestination> {
  final MeetingListController _controller =
      MeetingListController(meetingBridge: const RustMeetingBridge());
  final MeetingExportController _exportController = MeetingExportController(
    exportBridge: const RustExportBridge(),
    exportSaver: const FilePickerExportSaver(),
    exportSharer: Platform.isAndroid ? const AndroidExportSharer() : null,
    recordingSaver:
        const FilePickerExportSaver(dialogTitleOf: _recordingSaveDialogTitle),
  );
  final MeetingAttachmentsController _attachmentsController =
      MeetingAttachmentsController(
    attachmentBridge: const RustMeetingAttachmentBridge(),
    filesPicker: const PlatformAttachmentFilesPicker(),
  );

  @override
  void dispose() {
    _controller.dispose();
    _exportController.dispose();
    _attachmentsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.openMeetingId case final String meetingId) {
      return MeetingDetailScreen(
        controller: _controller,
        meetingId: meetingId,
        exportController: _exportController,
        attachmentsController: _attachmentsController,
        photoScreenBuilder: _photoScreenBuilder,
        speakersScreenBuilder: (BuildContext context, String meetingId) =>
            _VoiceGalleryDestination(meetingId: meetingId),
        projectsController: _projectsController,
        summariesController: _summariesController,
        editController: _meetingEditController,
        speakerRenamer: const RustSpeakerRenamer(),
        recordingsBridge: const RecordingsBridge(),
        focusStartMs: widget.openAtMs,
      );
    }
    return MeetingListScreen(
      controller: _controller,
      exportController: _exportController,
      attachmentsController: _attachmentsController,
      photoScreenBuilder: _photoScreenBuilder,
      speakersScreenBuilder: (BuildContext context, String meetingId) =>
          _VoiceGalleryDestination(meetingId: meetingId),
      projectsController: _projectsController,
      summariesController: _summariesController,
      editController: _meetingEditController,
      speakerRenamer: const RustSpeakerRenamer(),
      searchBridge: const SearchBridge(),
      chatBridge: _chatBridge,
      recordingsBridge: const RecordingsBridge(),
    );
  }
}

/// Chat with notes (#97); on the phone a paired computer answers by default (#107).
final ChatBridge _chatBridge =
    ChatBridge(canAskPairedComputer: Platform.isAndroid);

/// AI connections and meeting summaries (#95), shared by Settings and every meeting list; a
/// summary keeps being written when its page is left, so this lives as long as the app.
final SummariesController _summariesController = SummariesController(
  bridge: const LlmBridge(),
  handoff: _handoffController,
  summaryExport: SummaryExportController(
    bridge: const RustSummaryExportBridge(),
    saver: FilePickerExportSaver(dialogTitleOf: _summaryExportDialogTitle),
    privateDirectory: () async => (await getTemporaryDirectory()).path,
  ),
  asksPairedComputer: Platform.isAndroid,
);

/// The kept recording's save dialog title, read when it opens (#199).
String _recordingSaveDialogTitle() => l10n.saveTheRecording;

/// The summary export's save dialog title, read when it opens (#130).
String _summaryExportDialogTitle() => l10n.export;

/// Where hand-offs go: the Claude or ChatGPT app on Android (#114), their websites in the
/// browser on a computer (#126).
final HandoffPlatform _handoffPlatform = Platform.isAndroid
    ? const AndroidHandoffPlatform()
    : const DesktopHandoffPlatform();

/// Hands meetings to the owner's own Claude or ChatGPT and keeps a summary's answer (#114, #126).
/// It lives as long as the app, since the answer comes back after a switch of apps.
final HandoffController? _handoffController = Platform.isAndroid ||
        Platform.isLinux ||
        Platform.isMacOS ||
        Platform.isWindows
    ? HandoffController(
        // On a computer the owner pastes the message, so it carries the meeting.
        core: RustHandoffCore(inline: !Platform.isAndroid),
        platform: _handoffPlatform,
        onSummaryChanged: (String meetingId) =>
            unawaited(_summariesController.loadMeeting(meetingId)),
      )
    : null;

/// The owner's meeting notes and transcript corrections (#96), shared by every meeting view.
final MeetingEditController _meetingEditController = MeetingEditController();

/// Projects state (Issue #85), shared by the Projects tab, meeting pages and files shared from
/// other apps; it holds no resources, so it lives as long as the app.
final ProjectsController _projectsController = ProjectsController(
  projectBridge: const ProjectBridge(),
  meetingBridge: const RustMeetingBridge(),
  filesPicker: const PlatformProjectFilesPicker(),
);

/// Attaches files to the meeting being recorded from the Record screen; it holds no resources,
/// so it lives as long as the app.
final MeetingAttachmentsController _recordingAttachmentsController =
    MeetingAttachmentsController(
  attachmentBridge: const RustMeetingAttachmentBridge(),
  filesPicker: const PlatformAttachmentFilesPicker(),
);

/// Builds the camera for a meeting, or `null` on platforms without camera support (Linux),
/// which then offer file attachments only (Issue #54).
final MeetingScreenBuilder? _photoScreenBuilder = isCameraSupported
    ? (BuildContext context, String meetingId) =>
        _PhotoCaptureDestination(meetingId: meetingId)
    : null;

/// Owns the camera and its controller while the photo screen of one meeting is shown, so
/// leaving the screen turns the camera off.
final class _PhotoCaptureDestination extends StatefulWidget {
  const _PhotoCaptureDestination({required this.meetingId});

  final String meetingId;

  @override
  State<_PhotoCaptureDestination> createState() =>
      _PhotoCaptureDestinationState();
}

/// Creates and disposes the screen's controller.
final class _PhotoCaptureDestinationState
    extends State<_PhotoCaptureDestination> {
  late final PhotoCaptureController _controller = PhotoCaptureController(
    camera: PluginPhotoCamera(),
    attachmentBridge: const RustMeetingAttachmentBridge(),
    meetingId: widget.meetingId,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      PhotoCaptureScreen(controller: _controller);
}

/// Owns a voice gallery controller while the gallery is shown: for one meeting when `meetingId`
/// is given, otherwise for all of them.
final class _VoiceGalleryDestination extends StatefulWidget {
  const _VoiceGalleryDestination({this.meetingId});

  final String? meetingId;

  @override
  State<_VoiceGalleryDestination> createState() =>
      _VoiceGalleryDestinationState();
}

/// Creates and disposes the screen's controller and its review-clip player, so leaving the
/// screen stops playback and releases the platform player.
final class _VoiceGalleryDestinationState
    extends State<_VoiceGalleryDestination> {
  final AudioPlayer _reviewClipPlayer = AudioPlayer();
  late final VoiceGalleryController _controller = VoiceGalleryController(
    voiceGalleryBridge: RustVoiceGalleryBridge(audioPlayer: _reviewClipPlayer),
    meetingId: widget.meetingId,
  );

  @override
  void dispose() {
    _controller.dispose();
    unawaited(_reviewClipPlayer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      VoiceGalleryScreen(voiceGalleryController: _controller);
}

/// Owns a telemetry controller, so its polling timer stops when the Settings page is closed.
final class _TelemetryDestination extends StatefulWidget {
  const _TelemetryDestination();

  @override
  State<_TelemetryDestination> createState() => _TelemetryDestinationState();
}

/// Creates and disposes the destination's controller.
final class _TelemetryDestinationState extends State<_TelemetryDestination> {
  final TelemetryDashboardController _controller =
      TelemetryDashboardController(telemetryBridge: RustTelemetryBridge());

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TelemetryDashboardScreen(controller: _controller);
}

/// Owns the log settings controller while Settings is shown.
final class _SettingsDestination extends StatefulWidget {
  const _SettingsDestination({
    required this.appLockController,
    this.appLanguageController,
    this.paletteController,
    required this.languageController,
    this.callWatchController,
  });

  /// Koalino purple or the system's accent (#228), owned by the app.
  final AppPaletteController? paletteController;

  /// Android's app lock, or `null` on platforms without it.
  final AppLockController? appLockController;

  /// The app's language (#124), owned by the app.
  final AppLanguageController? appLanguageController;

  /// The transcription language, owned by the app.
  final TranscriptionLanguageController? languageController;

  /// The call watch (#111, desktops), owned by the app.
  final CallWatchController? callWatchController;

  @override
  State<_SettingsDestination> createState() => _SettingsDestinationState();
}

/// Creates the controller, reads the stored level, and disposes it when Settings is left.
final class _SettingsDestinationState extends State<_SettingsDestination> {
  final LogSettingsController _logSettingsController = LogSettingsController(
    logBridge: const RustLogBridge(),
    exportSaver: FilePickerExportSaver(dialogTitle: l10n.exportLogs),
    // Android shares from `cache/shared`, the folder `SharedFiles.kt` serves.
    logSharer: Platform.isAndroid ? const AndroidLogSharer() : null,
    sharedDirectory: () async =>
        Directory('${(await getTemporaryDirectory()).path}/shared'),
  );

  final TranscriptionRouteController _transcriptionRouteController =
      TranscriptionRouteController(p2pBridge: const RustP2pBridge());

  final NetworkSettingsController _networkSettingsController =
      NetworkSettingsController(p2pBridge: const RustP2pBridge());

  /// Settings → Developer (#187).
  final DeveloperSettingsController _developerSettingsController =
      DeveloperSettingsController(bridge: const RustDeveloperSettingsBridge());

  @override
  void initState() {
    super.initState();
    unawaited(_logSettingsController.load());
    unawaited(_developerSettingsController.load());
    unawaited(_transcriptionRouteController.load());
    unawaited(_networkSettingsController.load());
  }

  @override
  void dispose() {
    _logSettingsController.dispose();
    _transcriptionRouteController.dispose();
    _networkSettingsController.dispose();
    _developerSettingsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SettingsScreen(
        logSettingsController: _logSettingsController,
        developerSettingsController: _developerSettingsController,
        appLanguageController: widget.appLanguageController,
        paletteController: widget.paletteController,
        appLockController: widget.appLockController,
        telemetryScreenBuilder: (BuildContext context) =>
            const _TelemetryDestination(),
        devicesScreenBuilder: (BuildContext context) =>
            const _DevicesDestination(),
        transcriptionRouteController: _transcriptionRouteController,
        languageController: widget.languageController,
        networkSettingsController: _networkSettingsController,
        transcriptionSettingsBridge: const RustTranscriptionSettingsBridge(),
        recordingsBridge: const RecordingsBridge(),
        // The document pickers and the Keystore hand-over are Android's for now (#167).
        backupBridge: Platform.isAndroid ? const AndroidBackupBridge() : null,
        summariesController: _summariesController,
        // A folder of plain files is a desktop feature (#98).
        notesFolderBridge: Platform.isAndroid || Platform.isIOS
            ? null
            : const NotesFolderBridge(),
        // The read-only MCP server ships with the desktop apps only (#112).
        assistantAccessBridge: Platform.isAndroid || Platform.isIOS
            ? null
            : const AssistantAccessBridge(),
        callWatchController: widget.callWatchController,
      );
}

/// Owns a devices controller and polls only while the Devices destination is shown.
final class _DevicesDestination extends StatefulWidget {
  const _DevicesDestination();

  @override
  State<_DevicesDestination> createState() => _DevicesDestinationState();
}

/// Creates the controller, starts polling, and disposes both when the destination is left.
final class _DevicesDestinationState extends State<_DevicesDestination> {
  final DevicesController _controller =
      DevicesController(p2pBridge: const RustP2pBridge());

  @override
  void initState() {
    super.initState();
    _controller.startPolling();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DevicesScreen(controller: _controller);
}
