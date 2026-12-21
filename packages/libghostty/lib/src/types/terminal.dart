import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../generated/libghostty_enums.g.dart';

/// One binary-safe representation in an atomic clipboard write.
///
/// The bytes have already been decoded from any protocol encoding and are
/// copied into Dart-owned memory before the callback runs. Empty [data] is an
/// explicit empty representation; it does not request that the clipboard be
/// cleared.
@immutable
final class const ClipboardContent({
  /// MIME type of the representation.
  required final String mime,

  /// Decoded bytes owned by Dart.
  required final Uint8List data,
});

/// The synchronous answer to a [ClipboardReadRequest].
@immutable
final class const ClipboardReadReply({
  /// Outcome of the read.
  required final ClipboardReadResult result,

  /// Whether a successful credentialed request should be remembered.
  final bool remember = false,

  /// Clipboard representations returned to the terminal program.
  final List<ClipboardContent> contents = const [],

  /// MIME types available on the clipboard when requested.
  final List<String> available = const [],
});

/// A synchronous request to read clipboard representations.
@immutable
final class const ClipboardReadRequest({
  /// Whether the program requested the complete available MIME list.
  required final bool list,

  /// Name of the requesting program, when supplied by the protocol.
  required final String name,

  /// MIME types requested by the terminal program, in preference order.
  required final List<String> mimes,

  /// Whether the terminal already granted this program permission.
  required final bool granted,

  /// Clipboard source.
  required final ClipboardLocation location,

  /// Whether this request supplied credentials that can be remembered.
  required final bool canRemember,
});

/// A protocol-neutral request to replace or clear clipboard contents.
///
/// Every entry in [contents] represents the same logical value and should be
/// committed atomically. Empty [contents] requests that [location] be cleared.
/// OSC 52, iTerm2 OSC 1337, and Kitty OSC 5522 writes use this same normalized
/// representation.
@immutable
final class const ClipboardWrite({
  /// Clipboard destination.
  required final ClipboardLocation location,

  /// Representations of the value to commit atomically.
  required final List<ClipboardContent> contents,

  /// Name of the program requesting the write, when supplied by the protocol.
  final String name = '',

  /// Whether the terminal already granted this program permission.
  final bool granted = false,

  /// Whether this request supplied credentials that can be remembered.
  final bool canRemember = false,
});

/// An image decoded from PNG into top-to-bottom RGBA pixel bytes.
///
/// Return this from the PNG decoder callback. The binding copies [rgba] into
/// memory owned by libghostty before returning from the callback.
@immutable
final class const DecodedImage({
  /// Image width in pixels.
  required final int width,

  /// Image height in pixels.
  required final int height,

  /// RGBA bytes in row-major order.
  required final Uint8List rgba,
});

/// A desktop notification requested by terminal content through OSC 9 or
/// OSC 777.
///
/// Both strings are copied into Dart-owned memory. [title] is empty when the
/// protocol omits it.
@immutable
final class const DesktopNotification({
  /// Notification title.
  required final String title,

  /// Notification body.
  required final String body,
}) {
  @override
  int get hashCode => Object.hash(title, body);

  @override
  bool operator ==(Object other) =>
      other is DesktopNotification &&
      other.title == title &&
      other.body == body;
}

/// Primary device attributes (DA1) response data.
///
/// Response format: CSI ? Pp ; Ps... c
/// where Pp is the conformance level and Ps are feature codes.
@immutable
final class const DeviceAttributesPrimary({
  /// Conformance level (Pp parameter). For example, 62 for VT220.
  final int conformanceLevel = 62,

  /// DA1 feature codes (Ps parameters).
  final List<int> features = const [],
});

/// Response data for device attributes queries (DA1/DA2/DA3).
///
/// Return this from a device-attributes callback to respond to CSI c, CSI > c,
/// or CSI = c queries. The terminal reads whichever sub-structure matches the
/// request type.
@immutable
final class const DeviceAttributesResponse({
  /// Primary device attributes (DA1). Response to CSI c.
  final DeviceAttributesPrimary primary = const DeviceAttributesPrimary(),

  /// Secondary device attributes (DA2). Response to CSI > c.
  final DeviceAttributesSecondary secondary = const DeviceAttributesSecondary(),

  /// Tertiary device attributes (DA3). Response to CSI = c.
  final DeviceAttributesTertiary tertiary = const DeviceAttributesTertiary(),
});

/// Secondary device attributes (DA2) response data.
///
/// Response format: CSI > Pp ; Pv ; Pc c
@immutable
final class const DeviceAttributesSecondary({
  /// Terminal type identifier (Pp). For example, 1 for VT220.
  final int deviceType = 1,

  /// Firmware/patch version number (Pv).
  final int firmwareVersion = 0,

  /// ROM cartridge registration number (Pc). Always 0 for emulators.
  final int romCartridge = 0,
}) {
  @override
  int get hashCode => Object.hash(deviceType, firmwareVersion, romCartridge);

  @override
  bool operator ==(Object other) =>
      other is DeviceAttributesSecondary &&
      other.deviceType == deviceType &&
      other.firmwareVersion == firmwareVersion &&
      other.romCartridge == romCartridge;
}

/// Tertiary device attributes (DA3) response data.
///
/// Response format: DCS ! | D...D ST (DECRPTUI).
@immutable
final class const DeviceAttributesTertiary({
  /// Unit ID encoded as 8 uppercase hex digits in the response.
  final int unitId = 0,
}) {
  @override
  int get hashCode => unitId.hashCode;

  @override
  bool operator ==(Object other) =>
      other is DeviceAttributesTertiary && other.unitId == unitId;
}

/// A progress report requested by terminal content through OSC 9;4.
@immutable
final class const TerminalProgress({
  /// Literal state reported by the running program.
  required final TerminalProgressState state,

  /// Percentage from 0 through 100, or null when the protocol omits it.
  final int? progress,
}) {
  @override
  int get hashCode => Object.hash(state, progress);

  @override
  bool operator ==(Object other) =>
      other is TerminalProgress &&
      other.state == state &&
      other.progress == progress;
}

/// Memory held by a terminal's screens and Kitty graphics storage.
///
/// Resident bytes include compressed page storage but exclude Kitty image
/// bytes. Reading this value visits every screen page, so read it when
/// checking memory budgets instead of after every terminal write.
@immutable
final class const TerminalMemoryUsage({
  /// Whether this build can compress scrollback pages.
  required final bool compressionSupported,

  /// Number of pages allocated for the primary screen.
  required final int primaryPages,

  /// Address space reserved for primary screen pages.
  required final int primaryVirtualBytes,

  /// Resident primary screen bytes, including compressed page data.
  required final int primaryResidentBytes,

  /// Number of compressed primary screen pages.
  required final int primaryCompressedPages,

  /// Compressed primary data bytes, already included in resident bytes.
  required final int primaryCompressedBytes,

  /// Kitty image bytes stored for the primary screen.
  required final int primaryImageBytes,

  /// Number of pages allocated for the alternate screen.
  required final int alternatePages,

  /// Address space reserved for alternate screen pages.
  required final int alternateVirtualBytes,

  /// Resident alternate screen bytes, including compressed page data.
  required final int alternateResidentBytes,

  /// Number of compressed alternate screen pages.
  required final int alternateCompressedPages,

  /// Compressed alternate data bytes, already included in resident bytes.
  required final int alternateCompressedBytes,

  /// Kitty image bytes stored for the alternate screen.
  required final int alternateImageBytes,
}) {
  @override
  int get hashCode => Object.hashAll([
    compressionSupported,
    primaryPages,
    primaryVirtualBytes,
    primaryResidentBytes,
    primaryCompressedPages,
    primaryCompressedBytes,
    primaryImageBytes,
    alternatePages,
    alternateVirtualBytes,
    alternateResidentBytes,
    alternateCompressedPages,
    alternateCompressedBytes,
    alternateImageBytes,
  ]);

  @override
  bool operator ==(Object other) =>
      other is TerminalMemoryUsage &&
      other.compressionSupported == compressionSupported &&
      other.primaryPages == primaryPages &&
      other.primaryVirtualBytes == primaryVirtualBytes &&
      other.primaryResidentBytes == primaryResidentBytes &&
      other.primaryCompressedPages == primaryCompressedPages &&
      other.primaryCompressedBytes == primaryCompressedBytes &&
      other.primaryImageBytes == primaryImageBytes &&
      other.alternatePages == alternatePages &&
      other.alternateVirtualBytes == alternateVirtualBytes &&
      other.alternateResidentBytes == alternateResidentBytes &&
      other.alternateCompressedPages == alternateCompressedPages &&
      other.alternateCompressedBytes == alternateCompressedBytes &&
      other.alternateImageBytes == alternateImageBytes;
}

/// A valid OSC 7501 program status report received by a terminal.
@immutable
final class const TerminalProgramStatus({
  /// The program's reported state.
  required final ProgramStatusState state,

  /// What the program needs when [state] is blocked.
  required final ProgramStatusKind kind,

  /// Progress from 0 through 100, or null when the report omits it.
  required final int? progress,

  /// Record identifier. An empty value denotes the root program record.
  required final String id,

  /// Stable machine-readable program name.
  required final String app,

  /// Short human-readable record label.
  required final String title,

  /// Human-readable status message.
  required final String message,
}) {
  @override
  int get hashCode =>
      Object.hash(state, kind, progress, id, app, title, message);

  @override
  bool operator ==(Object other) =>
      other is TerminalProgramStatus &&
      other.state == state &&
      other.kind == kind &&
      other.progress == progress &&
      other.id == id &&
      other.app == app &&
      other.title == title &&
      other.message == message;
}

/// A shell integration event reported through OSC 133.
@immutable
final class const TerminalSemanticPrompt({
  /// The command lifecycle step reported by the shell.
  required final SemanticPromptKind kind,

  /// Which prompt started, meaningful when [kind] is prompt start.
  required final SemanticPromptPromptKind promptKind,

  /// The command's exit code, or null when the shell omitted it.
  required final int? exitCode,

  /// The command line about to run, or an empty string when unavailable.
  required final String command,

  /// Error detail for command completion, or an empty string when omitted.
  required final String error,
}) {
  @override
  int get hashCode => Object.hash(kind, promptKind, exitCode, command, error);

  @override
  bool operator ==(Object other) =>
      other is TerminalSemanticPrompt &&
      other.kind == kind &&
      other.promptKind == promptKind &&
      other.exitCode == exitCode &&
      other.command == command &&
      other.error == error;
}

/// An unsupported terminal string sequence captured by the terminal parser.
///
/// [content] is copied into Dart-owned memory and may contain arbitrary binary
/// data. [truncated] is true when the configured capture limit shortened it.
@immutable
final class const TerminalUnknownSequence({
  /// The protocol sequence family.
  required final TerminalUnknownSequenceTag tag,

  /// The captured sequence content, excluding its protocol delimiters.
  required final Uint8List content,

  /// Whether the byte limit or an allocation failure shortened the content.
  required final bool truncated,

  /// How an OSC sequence ended, or null for other sequence families.
  final OscTerminator? terminator,
});
