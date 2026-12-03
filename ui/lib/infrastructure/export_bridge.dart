// Exports a meeting through the Rust core (`note_taker_export_meeting`, Issue #48) and saves the
// result where the owner chooses. On desktops the save dialog only picks a path and the core
// writes there; on Android and iOS the dialog (the system document picker) takes the bytes.
// On Android an export can also go straight to another app through the share sheet (#114).
// A meeting's summary alone exports to PDF, text, Word or Markdown the same way (#130), with
// or without the meeting's pictures (#219).

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:note_taker_ui/l10n/l10n.dart';

import 'core_library.dart';

/// The formats the core exports.
enum MeetingExportFormat {
  /// A Markdown document (attachments copied into a folder beside it).
  markdown('markdown', 'md', 'Markdown'),

  /// A PDF document with embedded images.
  pdf('pdf', 'pdf', 'PDF'),

  /// Machine-readable JSON.
  json('json', 'json', 'JSON');

  const MeetingExportFormat(this.coreName, this.fileExtension, this.label);

  /// The `format` argument of `note_taker_export_meeting`.
  final String coreName;

  /// The file extension, without the dot.
  final String fileExtension;

  /// The name shown in the Export menu.
  final String label;
}

/// What an export produced.
sealed class MeetingExportResult {
  const MeetingExportResult();
}

/// The core wrote `filePath` (`sizeBytes` long).
final class MeetingExportSuccess extends MeetingExportResult {
  const MeetingExportSuccess({required this.filePath, required this.sizeBytes});

  final String filePath;
  final int sizeBytes;

  @override
  bool operator ==(Object other) =>
      other is MeetingExportSuccess &&
      other.filePath == filePath &&
      other.sizeBytes == sizeBytes;

  @override
  int get hashCode => Object.hash(filePath, sizeBytes);
}

/// The export failed; `errorCode` is the core's (`meeting_not_found`, `export_failed`, …).
final class MeetingExportFailure extends MeetingExportResult {
  const MeetingExportFailure({required this.errorCode});

  final String errorCode;

  @override
  bool operator ==(Object other) =>
      other is MeetingExportFailure && other.errorCode == errorCode;

  @override
  int get hashCode => errorCode.hashCode;
}

/// Decodes the core's export answer.
///
/// Inputs: The JSON returned by `note_taker_export_meeting`, or `null` when there was none.
/// Outputs: A success with the file, or a failure with the core's error code
/// (`runtime_unavailable` without an answer, `invalid_response` for malformed JSON).
/// Side effects: None.
MeetingExportResult meetingExportResultFromJson(String? responseJson) {
  if (responseJson == null) {
    return const MeetingExportFailure(errorCode: 'runtime_unavailable');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(responseJson);
  } on FormatException {
    return const MeetingExportFailure(errorCode: 'invalid_response');
  }
  if (decoded is! Map<String, Object?>) {
    return const MeetingExportFailure(errorCode: 'invalid_response');
  }
  final Object? filePath = decoded['file_path'];
  final Object? sizeBytes = decoded['size_bytes'];
  if (decoded['ok'] == true && filePath is String && sizeBytes is int) {
    return MeetingExportSuccess(filePath: filePath, sizeBytes: sizeBytes);
  }
  final Object? errorCode = decoded['error_code'];
  return MeetingExportFailure(
      errorCode: errorCode is String ? errorCode : 'invalid_response');
}

/// Exports meetings through the core.
abstract interface class ExportBridge {
  /// Exports `meetingId` as `format`.
  ///
  /// Inputs: The meeting, the format, where to write (`null`: the core's default export folder),
  /// and whether to include attachments.
  /// Outputs: The written file, or the failure.
  /// Side effects: Writes the export file (and, for Markdown, an attachments folder).
  Future<MeetingExportResult> exportMeeting(
    String meetingId,
    MeetingExportFormat format, {
    String? outputPath,
    bool includeAttachments = true,
  });
}

/// Calls `note_taker_export_meeting` on a background isolate, since it writes synchronously.
final class RustExportBridge implements ExportBridge {
  const RustExportBridge();

  @override
  Future<MeetingExportResult> exportMeeting(
    String meetingId,
    MeetingExportFormat format, {
    String? outputPath,
    bool includeAttachments = true,
  }) async {
    final String optionsJson = jsonEncode(<String, Object>{
      'include_attachments': includeAttachments,
      if (outputPath != null) 'output_path': outputPath,
    });
    final String coreFormat = format.coreName;
    final String? responseJson = await Isolate.run(
        () => _exportMeetingJson(meetingId, coreFormat, optionsJson));
    return meetingExportResultFromJson(responseJson);
  }
}

/// The formats a meeting's summary exports to (#130).
enum SummaryExportFormat {
  /// An A4 PDF.
  pdf('pdf'),

  /// Plain UTF-8 text.
  text('txt'),

  /// A Word document.
  word('docx'),

  /// The Markdown as stored.
  markdown('md');

  const SummaryExportFormat(this.coreName);

  /// The `format` argument of `note_taker_export_summary`; also the file extension.
  final String coreName;

  /// The file extension, without the dot.
  String get fileExtension => coreName;

  /// Whether the format can carry pictures (#219): all but plain text.
  bool get carriesPictures => this != SummaryExportFormat.text;

  /// The exported file's extension: `zip` for Markdown with pictures, which the core writes as
  /// the `.md` file plus an `images/` folder (#219); otherwise `fileExtension`.
  String exportedExtension({required bool withPictures}) =>
      withPictures && this == SummaryExportFormat.markdown
          ? 'zip'
          : fileExtension;

  /// The name shown in the Export menu; Markdown says when it becomes a zip (#219).
  String labelFor({required bool withPictures}) => switch (this) {
        SummaryExportFormat.pdf => 'PDF',
        SummaryExportFormat.text => l10n.plainTextFile,
        SummaryExportFormat.word => 'Word (.docx)',
        SummaryExportFormat.markdown =>
          withPictures ? l10n.markdownWithPictures : 'Markdown (.md)',
      };
}

/// Exports meeting summaries through the core (#130).
abstract interface class SummaryExportBridge {
  /// Writes `meetingId`'s summary as `format` at `outputPath`.
  ///
  /// Inputs: With `includePictures`, the meeting's pictures follow the summary under
  /// `picturesHeading` (#219); Markdown is then written as a zip.
  /// Outputs: The written file, or the failure (`no_summary`, `meeting_not_found`, …).
  /// Side effects: Writes the file.
  Future<MeetingExportResult> exportSummary(
      String meetingId, SummaryExportFormat format, String outputPath,
      {bool includePictures = false, String? picturesHeading});
}

/// Calls `note_taker_export_summary` on a background isolate, since it writes synchronously.
final class RustSummaryExportBridge implements SummaryExportBridge {
  const RustSummaryExportBridge();

  @override
  Future<MeetingExportResult> exportSummary(
      String meetingId, SummaryExportFormat format, String outputPath,
      {bool includePictures = false, String? picturesHeading}) async {
    final String coreFormat = format.coreName;
    final String optionsJson = jsonEncode(<String, Object?>{
      'include_pictures': includePictures,
      'pictures_heading': picturesHeading,
    });
    final String? responseJson = await Isolate.run(() =>
        _exportSummaryJson(meetingId, coreFormat, outputPath, optionsJson));
    return meetingExportResultFromJson(responseJson);
  }
}

/// Saves an export where the owner chooses.
abstract interface class ExportSaver {
  /// Whether the dialog takes the file's bytes (Android, iOS) instead of returning a path.
  bool get savesBytes;

  /// Asks where to save on a desktop.
  ///
  /// Inputs: The suggested file name. Outputs: The chosen path, or `null` when cancelled.
  /// Throws when no dialog can be shown (for example no zenity or kdialog on Linux).
  Future<String?> chooseSavePath(String suggestedFileName);

  /// Saves `bytes` through the system document picker on a phone.
  ///
  /// Outputs: true when saved, false when cancelled. Side effects: Writes the chosen document.
  Future<bool> saveBytes(String suggestedFileName, Uint8List bytes);
}

/// The save dialogs of `file_picker`.
final class FilePickerExportSaver implements ExportSaver {
  /// Creates the saver; `dialogTitle` names the dialog (the meeting export's by default), or
  /// `dialogTitleOf` reads the name when the dialog opens, in the app's language at that time.
  const FilePickerExportSaver(
      {String? dialogTitle, String Function()? dialogTitleOf})
      : _dialogTitle = dialogTitle,
        _dialogTitleOf = dialogTitleOf;

  final String? _dialogTitle;
  final String Function()? _dialogTitleOf;

  /// The dialog's title, in the app's language unless one was given.
  String get dialogTitle =>
      _dialogTitleOf?.call() ?? _dialogTitle ?? l10n.exportMeeting;

  @override
  bool get savesBytes => Platform.isAndroid || Platform.isIOS;

  /// Opens the desktop save dialog in the owner's Downloads folder.
  ///
  /// Without a start folder, Windows opens the process's working directory (System32 when
  /// launched by some shells). Side effects: Shows a modal dialog over the app window.
  @override
  Future<String?> chooseSavePath(String suggestedFileName) async =>
      FilePicker.platform.saveFile(
          dialogTitle: dialogTitle,
          fileName: suggestedFileName,
          initialDirectory: await _downloadsDirectoryPath(),
          lockParentWindow: true);

  @override
  Future<bool> saveBytes(String suggestedFileName, Uint8List bytes) async =>
      await FilePicker.platform.saveFile(
          dialogTitle: dialogTitle,
          fileName: suggestedFileName,
          bytes: bytes) !=
      null;
}

/// Shares exported files with another app.
abstract interface class ExportSharer {
  /// The folder exports to share are written into; only files directly inside it can be shared.
  Future<String> shareDirectory();

  /// Opens the share sheet with `paths` (in that folder) and `text`.
  ///
  /// Side effects: The app the owner picks gets read access to those files. Throws when the
  /// sheet cannot open.
  Future<void> shareFiles(List<String> paths, String text);
}

/// Android's share sheet, through `note_taker/share` (`SharedFiles.kt`).
final class AndroidExportSharer implements ExportSharer {
  /// Creates the sharer.
  const AndroidExportSharer();

  static const MethodChannel _channel = MethodChannel('note_taker/share');

  /// The hand-off folder under `cache/shared`, which Android's `SharedFileProvider` serves.
  @override
  Future<String> shareDirectory() async =>
      '${(await getTemporaryDirectory()).path}/shared/handoff';

  @override
  Future<void> shareFiles(List<String> paths, String text) =>
      _channel.invokeMethod<void>(
          'shareFiles', <String, Object?>{'paths': paths, 'text': text});
}

/// The Downloads folder's path, or `null` (the dialog's own default) when the platform has none.
///
/// Side effects: None; a failed lookup is treated as no folder.
Future<String?> downloadsDirectoryPath() => _downloadsDirectoryPath();

Future<String?> _downloadsDirectoryPath() async {
  try {
    return (await getDownloadsDirectory())?.path;
  } on Exception {
    return null;
  }
}

/// Calls `note_taker_export_meeting` and copies its answer out; runs inside the export isolate.
///
/// Outputs: The answer JSON, or `null` when the core returned none.
/// Side effects: The core writes the export; native strings are freed here.
String? _exportMeetingJson(
        String meetingId, String format, String optionsJson) =>
    _callExportFunction(
        'note_taker_export_meeting', meetingId, format, optionsJson);

/// Calls `note_taker_export_summary_with_options` (#130, #219); runs inside the export isolate.
///
/// Inputs: The meeting, the core format name, the file to write, and the options JSON
/// (`include_pictures`, `pictures_heading`).
/// Outputs: The answer JSON, or `null` when the core returned none.
/// Side effects: The core writes the file at `outputPath`; native strings are freed here.
String? _exportSummaryJson(
    String meetingId, String format, String outputPath, String optionsJson) {
  final DynamicLibrary coreLibrary = _openCoreLibrary();
  final _DartExportSummary exportSummary =
      coreLibrary.lookupFunction<_NativeExportSummary, _DartExportSummary>(
          'note_taker_export_summary_with_options');
  final _DartFreeString freeString =
      coreLibrary.lookupFunction<_NativeFreeString, _DartFreeString>(
          'note_taker_free_string');
  final Pointer<Utf8> nativeMeetingId = meetingId.toNativeUtf8();
  final Pointer<Utf8> nativeFormat = format.toNativeUtf8();
  final Pointer<Utf8> nativeOutputPath = outputPath.toNativeUtf8();
  final Pointer<Utf8> nativeOptions = optionsJson.toNativeUtf8();
  try {
    final Pointer<Utf8> response = exportSummary(
        nativeMeetingId, nativeFormat, nativeOutputPath, nativeOptions);
    if (response == nullptr) {
      return null;
    }
    try {
      return response.toDartString();
    } finally {
      freeString(response);
    }
  } finally {
    calloc
      ..free(nativeMeetingId)
      ..free(nativeFormat)
      ..free(nativeOutputPath)
      ..free(nativeOptions);
  }
}

/// Calls a core export function that takes three strings and answers JSON.
///
/// Outputs: The answer JSON, or `null` when the core returned none.
/// Side effects: Whatever the function does; native strings are freed here.
String? _callExportFunction(
    String symbol, String meetingId, String format, String optionsJson) {
  final DynamicLibrary coreLibrary = _openCoreLibrary();
  final _DartExportMeeting exportMeeting = coreLibrary
      .lookupFunction<_NativeExportMeeting, _DartExportMeeting>(symbol);
  final _DartFreeString freeString =
      coreLibrary.lookupFunction<_NativeFreeString, _DartFreeString>(
          'note_taker_free_string');
  final Pointer<Utf8> nativeMeetingId = meetingId.toNativeUtf8();
  final Pointer<Utf8> nativeFormat = format.toNativeUtf8();
  final Pointer<Utf8> nativeOptions = optionsJson.toNativeUtf8();
  try {
    final Pointer<Utf8> response =
        exportMeeting(nativeMeetingId, nativeFormat, nativeOptions);
    if (response == nullptr) {
      return null;
    }
    try {
      return response.toDartString();
    } finally {
      freeString(response);
    }
  } finally {
    calloc
      ..free(nativeMeetingId)
      ..free(nativeFormat)
      ..free(nativeOptions);
  }
}

/// Opens the platform's core library.
DynamicLibrary _openCoreLibrary() {
  return openCoreLibrary();
}

/// Represents `char *note_taker_export_meeting(const char *, const char *, const char *)`.
typedef _NativeExportMeeting = Pointer<Utf8> Function(
    Pointer<Utf8> meetingId, Pointer<Utf8> format, Pointer<Utf8> options);

/// Represents the Dart callable form of `note_taker_export_meeting`.
typedef _DartExportMeeting = Pointer<Utf8> Function(
    Pointer<Utf8> meetingId, Pointer<Utf8> format, Pointer<Utf8> options);

/// Represents `char *note_taker_export_summary_with_options(const char *meeting_id,
/// const char *format, const char *output_path, const char *options_json)` (#219).
typedef _NativeExportSummary = Pointer<Utf8> Function(Pointer<Utf8> meetingId,
    Pointer<Utf8> format, Pointer<Utf8> outputPath, Pointer<Utf8> options);

/// Represents the Dart callable form of `note_taker_export_summary_with_options`.
typedef _DartExportSummary = Pointer<Utf8> Function(Pointer<Utf8> meetingId,
    Pointer<Utf8> format, Pointer<Utf8> outputPath, Pointer<Utf8> options);

/// Represents `void note_taker_free_string(char *)`.
typedef _NativeFreeString = Void Function(Pointer<Utf8> value);

/// Represents the Dart callable form of `note_taker_free_string`.
typedef _DartFreeString = void Function(Pointer<Utf8> value);
