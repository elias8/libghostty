import 'dart:convert';
import 'dart:typed_data';

import '../../generated/libghostty_enums.g.dart';

final class _PackedBit(final int lsb, final int width) {
  final int mask = (1 << width) - 1;
}

_PackedBit _bit(Map<String, dynamic> value, String name, int totalWidth) {
  final lsb = _requiredNonNegativeInt(value, 'lsb', name);
  final width = _positiveInt(value, 'width');
  if (lsb + width > totalWidth) {
    throw FormatException('Packed cell bit "$name" exceeds its container.');
  }
  return _PackedBit(lsb, width);
}

void _checkKeys(
  Map<String, dynamic> value,
  Set<String> expected,
  String context,
) {
  for (final key in value.keys) {
    if (!expected.contains(key)) {
      throw FormatException(
        'Layout metadata has an unknown $context field: $key.',
      );
    }
  }
  for (final key in expected) {
    if (!value.containsKey(key)) {
      throw FormatException('Layout metadata is missing $context field: $key.');
    }
  }
}

Map<String, dynamic> _decodeLayoutJson(String source) {
  final value = jsonDecode(source);
  if (value is! Map) {
    throw const FormatException('Layout metadata must have an object root.');
  }
  return value.cast<String, dynamic>();
}

Map<String, _PackedBit> _packedArm(
  Map<String, dynamic> arms,
  String name,
  _PackedBit content,
  Map<String, String> fields,
) {
  final value = _requiredMap(arms, name);
  if (value['kind'] != 'packed' || value['width'] != content.width) {
    throw FormatException('Packed cell arm "$name" has an invalid width.');
  }
  final bits = _requiredMap(value, 'bits');
  _checkKeys(bits, fields.keys.toSet(), name);
  final parsed = <String, _PackedBit>{};
  for (final field in fields.entries) {
    final bit = _scalarBit(bits, field.key, field.value, content.width);
    parsed[field.key] = _PackedBit(content.lsb + bit.lsb, bit.width);
  }
  _validateDisjoint(parsed.values, name);
  return parsed;
}

int _positiveInt(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is int && result > 0) return result;
  throw FormatException(
    'Layout metadata field "$key" must be a positive integer.',
  );
}

Map<String, dynamic> _requiredMap(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is Map<String, dynamic>) return result;
  throw FormatException('Layout metadata field "$key" must be an object.');
}

int _requiredNonNegativeInt(
  Map<String, dynamic> value,
  String key,
  String context,
) {
  final result = value[key];
  if (result is int && result >= 0) return result;
  throw FormatException(
    'Layout metadata field "$key" for "$context" must be a '
    'non-negative integer.',
  );
}

String _requiredString(Map<String, dynamic> value, String key) {
  final result = value[key];
  if (result is String && result.isNotEmpty) return result;
  throw FormatException(
    'Layout metadata field "$key" must be a non-empty string.',
  );
}

int _requireStruct(Map<String, dynamic> descriptor, String name) {
  if (descriptor['kind'] != 'struct') {
    throw FormatException('Layout metadata type "$name" is not a struct.');
  }
  return _requiredNonNegativeInt(descriptor, 'size', name);
}

_PackedBit _scalarBit(
  Map<String, dynamic> bits,
  String name,
  String type,
  int totalWidth,
) {
  final value = _requiredMap(bits, name);
  if (value['kind'] != null || value['type'] != type) {
    throw FormatException('Packed cell bit "$name" has an invalid type.');
  }
  final bit = _bit(value, name, totalWidth);
  final width = bit.width;
  final valid = switch (type) {
    'bool' => width == 1,
    'GhosttyStyleId' => width == 16,
    'u21' => width == 21,
    'GhosttyColorPaletteIndex' || 'u8' => width == 8,
    'GhosttyCellContentTag' ||
    'GhosttyCellWide' ||
    'GhosttyCellSemanticContent' => width >= 2,
    _ => false,
  };
  if (!valid) {
    throw FormatException('Unsupported packed scalar width for $type: $width.');
  }
  return bit;
}

void _validateDisjoint(Iterable<_PackedBit> bits, String context) {
  final ordered = bits.toList()..sort((a, b) => a.lsb.compareTo(b.lsb));
  for (var i = 1; i < ordered.length; i++) {
    if (ordered[i - 1].lsb + ordered[i - 1].width > ordered[i].lsb) {
      throw FormatException('$context contains overlapping bits.');
    }
  }
}

/// Precomputed C struct sizes and field offsets for WASM32.
///
/// Parsed once from [ghostty_type_json] at initialization. All fields
/// are final ints resolved from the JSON, so method calls use direct
/// field access with no map lookups.
final class Layouts._(
  Map<String, dynamic> types,
  final int maxAlignment,
  final PackedCellLayout cellLayout,
) {
  // GhosttyCellsView
  late final int cellsViewSize;
  late final int cellsViewPtr;
  late final int cellsViewLen;

  // GhosttyBuffer
  late final int bufferSize;
  late final int bufferPtr;
  late final int bufferCap;
  late final int bufferLen;

  // GhosttyWriter
  late final int writerSize;
  late final int writerWrite;
  late final int writerUserdata;

  // GhosttyClipboardContent
  late final int clipboardContentSize;
  late final int clipboardContentMime;
  late final int clipboardContentData;

  // GhosttyClipboardWrite
  late final int clipboardWriteSize;
  late final int clipboardWriteLocation;
  late final int clipboardWriteContents;
  late final int clipboardWriteContentsLen;
  late final int clipboardWriteName;
  late final int clipboardWriteGranted;
  late final int clipboardWriteCanRemember;
  late final int clipboardWriteCtx;
  late final int clipboardWriteReply;

  // GhosttyClipboardRead
  late final int clipboardReadSize;
  late final int clipboardReadLocation;
  late final int clipboardReadMimes;
  late final int clipboardReadMimesLen;
  late final int clipboardReadList;
  late final int clipboardReadName;
  late final int clipboardReadGranted;
  late final int clipboardReadCanRemember;
  late final int clipboardReadCtx;
  late final int clipboardReadReply;

  // GhosttyClipboardWriteReply
  late final int clipboardWriteReplySize;
  late final int clipboardWriteReplySizeField;
  late final int clipboardWriteReplyResult;
  late final int clipboardWriteReplyRemember;

  // GhosttyClipboardReadReply
  late final int clipboardReadReplySize;
  late final int clipboardReadReplySizeField;
  late final int clipboardReadReplyResult;
  late final int clipboardReadReplyContents;
  late final int clipboardReadReplyContentsLen;
  late final int clipboardReadReplyAvailable;
  late final int clipboardReadReplyAvailableLen;
  late final int clipboardReadReplyRemember;

  // GhosttyPaste
  late final int pasteSize;
  late final int pasteSizeField;
  late final int pasteLocation;
  late final int pasteSource;
  late final int pasteMimes;
  late final int pasteMimesLen;
  late final int pasteReader;
  late final int pasteReaderUserdata;
  late final int pasteAllowUnsafe;

  // GhosttySelectionBuffer
  late final int selectionBufferSize;
  late final int selectionBufferPtr;
  late final int selectionBufferCap;
  late final int selectionBufferLen;

  // GhosttyTerminalDesktopNotification
  late final int desktopNotificationSize;
  late final int desktopNotificationTitle;
  late final int desktopNotificationBody;

  // GhosttyTerminalProgressReport
  late final int terminalProgressReportSize;
  late final int terminalProgressReportState;
  late final int terminalProgressReportProgress;

  // GhosttyTerminalResizeWindow
  late final int resizeWindowTag;
  late final int resizeWindowRows;
  late final int resizeWindowColumns;

  // GhosttyTerminalModeConfig
  late final int terminalModeConfigSize;
  late final int terminalModeConfigMode;
  late final int terminalModeConfigValue;

  // GhosttyColorRgb
  late final int colorRgbSize;
  late final int colorRgbR;
  late final int colorRgbG;
  late final int colorRgbB;

  // GhosttyColorX11Entry
  late final int colorX11EntrySize;
  late final int colorX11EntryName;
  late final int colorX11EntryColor;

  // GhosttyDeviceAttributes
  late final int deviceAttrsFeatures;
  late final int deviceAttrsNumFeatures;
  late final int deviceAttrsDeviceType;
  late final int deviceAttrsFirmwareVersion;
  late final int deviceAttrsRomCartridge;
  late final int deviceAttrsUnitId;

  // GhosttySelection
  late final int selectionSize;
  late final int selectionStart;
  late final int selectionEnd;
  late final int selectionRectangle;

  // GhosttyTerminalSelectWordOptions
  late final int selectWordSize;
  late final int selectWordRef;
  late final int selectWordBoundaryCodepoints;
  late final int selectWordBoundaryCodepointsLen;

  // GhosttyTerminalSelectWordBetweenOptions
  late final int selectWordBetweenSize;
  late final int selectWordBetweenStart;
  late final int selectWordBetweenEnd;
  late final int selectWordBetweenBoundaryCodepoints;
  late final int selectWordBetweenBoundaryCodepointsLen;

  // GhosttyTerminalSelectLineOptions
  late final int selectLineSize;
  late final int selectLineRef;
  late final int selectLineWhitespace;
  late final int selectLineWhitespaceLen;
  late final int selectLineSemanticPromptBoundary;

  // GhosttyGridRef
  late final int gridRefSize;
  late final int gridRefNode;
  late final int gridRefX;
  late final int gridRefY;

  // GhosttyKittyGraphicsPlacementRenderInfo
  late final int kittyRenderInfoSize;
  late final int kittyRenderInfoPixelWidth;
  late final int kittyRenderInfoPixelHeight;
  late final int kittyRenderInfoGridCols;
  late final int kittyRenderInfoGridRows;
  late final int kittyRenderInfoViewportCol;
  late final int kittyRenderInfoViewportRow;
  late final int kittyRenderInfoViewportVisible;
  late final int kittyRenderInfoSourceX;
  late final int kittyRenderInfoSourceY;
  late final int kittyRenderInfoSourceWidth;
  late final int kittyRenderInfoSourceHeight;

  // GhosttyPointCoordinate
  late final int pointCoordinateSize;
  late final int pointCoordinateX;
  late final int pointCoordinateY;

  // GhosttyCodepoints
  late final int codepointsSize;
  late final int codepointsPtr;
  late final int codepointsLen;

  // GhosttySurfacePosition
  late final int surfacePositionSize;
  late final int surfacePositionX;
  late final int surfacePositionY;

  // GhosttySelectionGestureBehaviors
  late final int gestureBehaviorsSize;
  late final int gestureBehaviorsSingleClick;
  late final int gestureBehaviorsDoubleClick;
  late final int gestureBehaviorsTripleClick;

  // GhosttySelectionGestureGeometry
  late final int gestureGeometrySize;
  late final int gestureGeometryColumns;
  late final int gestureGeometryCellWidth;
  late final int gestureGeometryPaddingLeft;
  late final int gestureGeometryScreenHeight;

  // GhosttyMouseEncoderSize
  late final int mouseEncoderSizeSize;
  late final int mouseEncoderSizeScreenWidth;
  late final int mouseEncoderSizeScreenHeight;
  late final int mouseEncoderSizeCellWidth;
  late final int mouseEncoderSizeCellHeight;
  late final int mouseEncoderSizePaddingTop;
  late final int mouseEncoderSizePaddingBottom;
  late final int mouseEncoderSizePaddingRight;
  late final int mouseEncoderSizePaddingLeft;

  // GhosttyMousePosition
  late final int mousePosSize;
  late final int mousePosY;

  // GhosttyPoint
  late final int pointSize;
  late final int pointX;
  late final int pointY;

  // GhosttyRenderStateColors
  late final int colorsSize;
  late final int colorsBg;
  late final int colorsFg;
  late final int colorsCursor;
  late final int colorsCursorHasValue;
  late final int colorsPalette;

  // GhosttyRenderStateCursor
  late final int cursorSize;
  late final int cursorViewportHasValue;
  late final int cursorViewportX;
  late final int cursorViewportY;
  late final int cursorWideTail;
  late final int cursorVisible;
  late final int cursorBlinking;
  late final int cursorPasswordInput;
  late final int cursorVisualStyle;

  // GhosttyRenderStateRowSelection
  late final int renderRowSelectionSize;
  late final int renderRowSelectionStartX;
  late final int renderRowSelectionEndX;

  late final int renderOverscanSize;
  late final int renderOverscanAbove;
  late final int renderOverscanBelow;

  late final int renderRowIdSize;
  late final int renderRowIdBits;

  // GhosttySizeReportSize
  late final int sizeReportSize;
  late final int sizeReportColumns;
  late final int sizeReportCellWidth;
  late final int sizeReportCellHeight;

  // GhosttyString
  late final int stringSize;
  late final int stringPtr;
  late final int stringLen;

  // GhosttyStyle
  late final int styleSize;
  late final int styleFg;
  late final int styleBg;
  late final int styleUnderlineColor;
  late final int styleFlags;

  // GhosttyStyleColor
  late final int styleColorR;
  late final int styleColorG;
  late final int styleColorB;

  // GhosttyTerminalScrollbar
  late final int scrollbarSize;
  late final int scrollbarOffset;
  late final int scrollbarVisible;

  // GhosttyTerminalScrollViewport
  late final int scrollViewportSize;
  late final int scrollViewportDelta;

  // GhosttySysImage
  late final int sysImageSize;
  late final int sysImageWidth;
  late final int sysImageHeight;
  late final int sysImageData;
  late final int sysImageDataLen;

  // GhosttySgrAttribute
  late final int sgrAttributeSize;

  // GhosttyTerminalUnknownSequence
  late final int unknownSequenceSize;
  late final int unknownSequenceTag;
  late final int unknownSequenceValue;

  // GhosttyTerminalUnknownStringSequence
  late final int unknownStringSequenceSize;
  late final int unknownStringSequenceTruncated;
  late final int unknownStringSequenceContent;

  late final int unknownOscSequenceSize;
  late final int unknownOscSequenceTruncated;
  late final int unknownOscSequenceContent;
  late final int unknownOscSequenceTerminator;

  late final int terminalMemoryUsageSize;
  late final int terminalMemoryUsageCompressionSupported;
  late final int terminalMemoryUsagePrimaryPages;
  late final int terminalMemoryUsagePrimaryVirtualBytes;
  late final int terminalMemoryUsagePrimaryResidentBytes;
  late final int terminalMemoryUsagePrimaryCompressedPages;
  late final int terminalMemoryUsagePrimaryCompressedBytes;
  late final int terminalMemoryUsagePrimaryImageBytes;
  late final int terminalMemoryUsageAlternatePages;
  late final int terminalMemoryUsageAlternateVirtualBytes;
  late final int terminalMemoryUsageAlternateResidentBytes;
  late final int terminalMemoryUsageAlternateCompressedPages;
  late final int terminalMemoryUsageAlternateCompressedBytes;
  late final int terminalMemoryUsageAlternateImageBytes;

  late final int terminalProgramStatusSize;
  late final int terminalProgramStatusState;
  late final int terminalProgramStatusKind;
  late final int terminalProgramStatusProgress;
  late final int terminalProgramStatusId;
  late final int terminalProgramStatusApp;
  late final int terminalProgramStatusTitle;
  late final int terminalProgramStatusMessage;

  late final int terminalSemanticPromptSize;
  late final int terminalSemanticPromptKind;
  late final int terminalSemanticPromptPromptKind;
  late final int terminalSemanticPromptHasExitCode;
  late final int terminalSemanticPromptExitCode;
  late final int terminalSemanticPromptCommand;
  late final int terminalSemanticPromptError;

  factory fromJson(String source) {
    final root = _decodeLayoutJson(source);
    _checkKeys(root, const {
      'schema',
      'abi',
      'library_version',
      'commit',
      'dirty',
      'types',
    }, 'manifest');
    final schema = root['schema'];
    if (schema != 1) {
      throw FormatException('Unsupported layout metadata schema: $schema.');
    }

    final abi = _requiredMap(root, 'abi');
    _checkKeys(abi, const {
      'target',
      'os',
      'environment',
      'pointer_size',
      'usize_size',
      'max_alignment',
      'endian',
    }, 'abi');
    if (abi['target'] != 'wasm32') {
      throw FormatException(
        'Unsupported layout metadata target: ${abi['target']}.',
      );
    }
    if (abi['pointer_size'] != 4 || abi['usize_size'] != 4) {
      throw const FormatException(
        'Wasm layout metadata must use 32-bit pointers and usize.',
      );
    }
    if (abi['endian'] != 'little') {
      throw FormatException(
        'Unsupported Wasm layout metadata endianness: ${abi['endian']}.',
      );
    }
    final maxAlignment = _positiveInt(abi, 'max_alignment');
    _requiredString(root, 'library_version');
    final commit = root['commit'];
    if (commit != null && commit is! String) {
      throw const FormatException(
        'Layout metadata field "commit" must be a string or null.',
      );
    }
    final dirty = root['dirty'];
    if (dirty != null && dirty is! bool) {
      throw const FormatException(
        'Layout metadata field "dirty" must be a boolean or null.',
      );
    }
    final types = _requiredMap(root, 'types');
    final cellLayout = PackedCellLayout.fromTypes(types);
    return Layouts._(types, maxAlignment, cellLayout);
  }

  this {
    var struct = _Struct(types, 'GhosttyCellsView');
    cellsViewSize = struct.size;
    cellsViewPtr = struct['ptr'];
    cellsViewLen = struct['len'];

    struct = _Struct(types, 'GhosttyBuffer');
    bufferSize = struct.size;
    bufferPtr = struct['ptr'];
    bufferCap = struct['cap'];
    bufferLen = struct['len'];

    struct = _Struct(types, 'GhosttyWriter');
    writerSize = struct.size;
    writerWrite = struct['write'];
    writerUserdata = struct['userdata'];

    struct = _Struct(types, 'GhosttyClipboardContent');
    clipboardContentSize = struct.size;
    clipboardContentMime = struct['mime'];
    clipboardContentData = struct['data'];

    struct = _Struct(types, 'GhosttyClipboardWrite');
    clipboardWriteSize = struct.size;
    clipboardWriteLocation = struct['location'];
    clipboardWriteContents = struct['contents'];
    clipboardWriteContentsLen = struct['contents_len'];
    clipboardWriteName = struct['name'];
    clipboardWriteGranted = struct['granted'];
    clipboardWriteCanRemember = struct['can_remember'];
    clipboardWriteCtx = struct['ctx'];
    clipboardWriteReply = struct['reply'];

    struct = _Struct(types, 'GhosttyClipboardRead');
    clipboardReadSize = struct.size;
    clipboardReadLocation = struct['location'];
    clipboardReadMimes = struct['mimes'];
    clipboardReadMimesLen = struct['mimes_len'];
    clipboardReadList = struct['list'];
    clipboardReadName = struct['name'];
    clipboardReadGranted = struct['granted'];
    clipboardReadCanRemember = struct['can_remember'];
    clipboardReadCtx = struct['ctx'];
    clipboardReadReply = struct['reply'];

    struct = _Struct(types, 'GhosttyClipboardWriteReply');
    clipboardWriteReplySize = struct.size;
    clipboardWriteReplySizeField = struct['size'];
    clipboardWriteReplyResult = struct['result'];
    clipboardWriteReplyRemember = struct['remember'];

    struct = _Struct(types, 'GhosttyClipboardReadReply');
    clipboardReadReplySize = struct.size;
    clipboardReadReplySizeField = struct['size'];
    clipboardReadReplyResult = struct['result'];
    clipboardReadReplyContents = struct['contents'];
    clipboardReadReplyContentsLen = struct['contents_len'];
    clipboardReadReplyAvailable = struct['available'];
    clipboardReadReplyAvailableLen = struct['available_len'];
    clipboardReadReplyRemember = struct['remember'];

    struct = _Struct(types, 'GhosttyPaste');
    pasteSize = struct.size;
    pasteSizeField = struct['size'];
    pasteLocation = struct['location'];
    pasteSource = struct['source'];
    pasteMimes = struct['mimes'];
    pasteMimesLen = struct['mimes_len'];
    final pasteReaderStruct = _Struct(types, 'GhosttyMimeReader');
    pasteReader = struct['reader'] + pasteReaderStruct['read'];
    pasteReaderUserdata = struct['reader'] + pasteReaderStruct['userdata'];
    pasteAllowUnsafe = struct['allow_unsafe'];

    struct = _Struct(types, 'GhosttySelectionBuffer');
    selectionBufferSize = struct.size;
    selectionBufferPtr = struct['ptr'];
    selectionBufferCap = struct['cap'];
    selectionBufferLen = struct['len'];

    struct = _Struct(types, 'GhosttyTerminalDesktopNotification');
    desktopNotificationSize = struct.size;
    desktopNotificationTitle = struct['title'];
    desktopNotificationBody = struct['body'];

    struct = _Struct(types, 'GhosttyTerminalProgressReport');
    terminalProgressReportSize = struct.size;
    terminalProgressReportState = struct['state'];
    terminalProgressReportProgress = struct['progress'];

    struct = _Struct(types, 'GhosttyTerminalResizeWindow');
    resizeWindowTag = struct['tag'];
    final grid = _Struct(types, 'GhosttyTerminalResizeWindowGrid');
    resizeWindowRows = struct['value'] + grid['rows'];
    resizeWindowColumns = struct['value'] + grid['columns'];

    struct = _Struct(types, 'GhosttyTerminalModeConfig');
    terminalModeConfigSize = struct.size;
    terminalModeConfigMode = struct['mode'];
    terminalModeConfigValue = struct['value'];

    struct = _Struct(types, 'GhosttyColorRgb');
    colorRgbSize = struct.size;
    colorRgbR = struct['r'];
    colorRgbG = struct['g'];
    colorRgbB = struct['b'];

    struct = _Struct(types, 'GhosttyColorX11Entry');
    colorX11EntrySize = struct.size;
    colorX11EntryName = struct['name'];
    colorX11EntryColor = struct['color'];

    struct = _Struct(types, 'GhosttyDeviceAttributes');
    final primaryOff = struct['primary'];
    final secondaryOff = struct['secondary'];
    final tertiaryOff = struct['tertiary'];
    var sub = _Struct(types, 'GhosttyDeviceAttributesPrimary');
    deviceAttrsFeatures = primaryOff + sub['features'];
    deviceAttrsNumFeatures = primaryOff + sub['num_features'];
    sub = _Struct(types, 'GhosttyDeviceAttributesSecondary');
    deviceAttrsDeviceType = secondaryOff + sub['device_type'];
    deviceAttrsFirmwareVersion = secondaryOff + sub['firmware_version'];
    deviceAttrsRomCartridge = secondaryOff + sub['rom_cartridge'];
    sub = _Struct(types, 'GhosttyDeviceAttributesTertiary');
    deviceAttrsUnitId = tertiaryOff + sub['unit_id'];

    struct = _Struct(types, 'GhosttySelection');
    selectionSize = struct.size;
    selectionStart = struct['start'];
    selectionEnd = struct['end'];
    selectionRectangle = struct['rectangle'];

    struct = _Struct(types, 'GhosttyTerminalSelectWordOptions');
    selectWordSize = struct.size;
    selectWordRef = struct['ref'];
    selectWordBoundaryCodepoints = struct['boundary_codepoints'];
    selectWordBoundaryCodepointsLen = struct['boundary_codepoints_len'];

    struct = _Struct(types, 'GhosttyTerminalSelectWordBetweenOptions');
    selectWordBetweenSize = struct.size;
    selectWordBetweenStart = struct['start'];
    selectWordBetweenEnd = struct['end'];
    selectWordBetweenBoundaryCodepoints = struct['boundary_codepoints'];
    selectWordBetweenBoundaryCodepointsLen = struct['boundary_codepoints_len'];

    struct = _Struct(types, 'GhosttyTerminalSelectLineOptions');
    selectLineSize = struct.size;
    selectLineRef = struct['ref'];
    selectLineWhitespace = struct['whitespace'];
    selectLineWhitespaceLen = struct['whitespace_len'];
    selectLineSemanticPromptBoundary = struct['semantic_prompt_boundary'];

    struct = _Struct(types, 'GhosttyGridRef');
    gridRefSize = struct.size;
    gridRefNode = struct['node'];
    gridRefX = struct['x'];
    gridRefY = struct['y'];

    struct = _Struct(types, 'GhosttyKittyGraphicsPlacementRenderInfo');
    kittyRenderInfoSize = struct.size;
    kittyRenderInfoPixelWidth = struct['pixel_width'];
    kittyRenderInfoPixelHeight = struct['pixel_height'];
    kittyRenderInfoGridCols = struct['grid_cols'];
    kittyRenderInfoGridRows = struct['grid_rows'];
    kittyRenderInfoViewportCol = struct['viewport_col'];
    kittyRenderInfoViewportRow = struct['viewport_row'];
    kittyRenderInfoViewportVisible = struct['viewport_visible'];
    kittyRenderInfoSourceX = struct['source_x'];
    kittyRenderInfoSourceY = struct['source_y'];
    kittyRenderInfoSourceWidth = struct['source_width'];
    kittyRenderInfoSourceHeight = struct['source_height'];

    struct = _Struct(types, 'GhosttyMouseEncoderSize');
    mouseEncoderSizeSize = struct.size;
    mouseEncoderSizeScreenWidth = struct['screen_width'];
    mouseEncoderSizeScreenHeight = struct['screen_height'];
    mouseEncoderSizeCellWidth = struct['cell_width'];
    mouseEncoderSizeCellHeight = struct['cell_height'];
    mouseEncoderSizePaddingTop = struct['padding_top'];
    mouseEncoderSizePaddingBottom = struct['padding_bottom'];
    mouseEncoderSizePaddingRight = struct['padding_right'];
    mouseEncoderSizePaddingLeft = struct['padding_left'];

    struct = _Struct(types, 'GhosttyMousePosition');
    mousePosSize = struct.size;
    mousePosY = struct['y'];

    struct = _Struct(types, 'GhosttyPoint');
    pointSize = struct.size;
    final valueOff = struct['value'];
    sub = _Struct(types, 'GhosttyPointCoordinate');
    pointX = valueOff + sub['x'];
    pointY = valueOff + sub['y'];
    pointCoordinateSize = sub.size;
    pointCoordinateX = sub['x'];
    pointCoordinateY = sub['y'];

    struct = _Struct(types, 'GhosttyCodepoints');
    codepointsSize = struct.size;
    codepointsPtr = struct['ptr'];
    codepointsLen = struct['len'];

    struct = _Struct(types, 'GhosttySurfacePosition');
    surfacePositionSize = struct.size;
    surfacePositionX = struct['x'];
    surfacePositionY = struct['y'];

    struct = _Struct(types, 'GhosttySelectionGestureBehaviors');
    gestureBehaviorsSize = struct.size;
    gestureBehaviorsSingleClick = struct['single_click'];
    gestureBehaviorsDoubleClick = struct['double_click'];
    gestureBehaviorsTripleClick = struct['triple_click'];

    struct = _Struct(types, 'GhosttySelectionGestureGeometry');
    gestureGeometrySize = struct.size;
    gestureGeometryColumns = struct['columns'];
    gestureGeometryCellWidth = struct['cell_width'];
    gestureGeometryPaddingLeft = struct['padding_left'];
    gestureGeometryScreenHeight = struct['screen_height'];

    struct = _Struct(types, 'GhosttyRenderStateColors');
    colorsSize = struct.size;
    colorsBg = struct['background'];
    colorsFg = struct['foreground'];
    colorsCursor = struct['cursor'];
    colorsCursorHasValue = struct['cursor_has_value'];
    colorsPalette = struct['palette'];

    struct = _Struct(types, 'GhosttyRenderStateCursor');
    cursorSize = struct.size;
    cursorViewportHasValue = struct['viewport_has_value'];
    cursorViewportX = struct['viewport_x'];
    cursorViewportY = struct['viewport_y'];
    cursorWideTail = struct['wide_tail'];
    cursorVisible = struct['visible'];
    cursorBlinking = struct['blinking'];
    cursorPasswordInput = struct['password_input'];
    cursorVisualStyle = struct['visual_style'];

    struct = _Struct(types, 'GhosttyRenderStateRowSelection');
    renderRowSelectionSize = struct.size;
    renderRowSelectionStartX = struct['start_x'];
    renderRowSelectionEndX = struct['end_x'];

    struct = _Struct(types, 'GhosttyRenderStateOverscan');
    renderOverscanSize = struct.size;
    renderOverscanAbove = struct['above'];
    renderOverscanBelow = struct['below'];

    struct = _Struct(types, 'GhosttyRenderStateRowId');
    renderRowIdSize = struct.size;
    renderRowIdBits = struct['bits'];

    struct = _Struct(types, 'GhosttySizeReportSize');
    sizeReportSize = struct.size;
    sizeReportColumns = struct['columns'];
    sizeReportCellWidth = struct['cell_width'];
    sizeReportCellHeight = struct['cell_height'];

    struct = _Struct(types, 'GhosttyString');
    stringSize = struct.size;
    stringPtr = struct['ptr'];
    stringLen = struct['len'];

    struct = _Struct(types, 'GhosttyStyle');
    styleSize = struct.size;
    styleFg = struct['fg_color'];
    styleBg = struct['bg_color'];
    styleUnderlineColor = struct['underline_color'];
    styleFlags = struct['flags'];

    struct = _Struct(types, 'GhosttyStyleColor');
    final scValueOff = struct['value'];
    sub = _Struct(types, 'GhosttyColorRgb');
    styleColorR = scValueOff + sub['r'];
    styleColorG = scValueOff + sub['g'];
    styleColorB = scValueOff + sub['b'];

    struct = _Struct(types, 'GhosttyTerminalScrollbar');
    scrollbarSize = struct.size;
    scrollbarOffset = struct['offset'];
    scrollbarVisible = struct['len'];

    struct = _Struct(types, 'GhosttyTerminalScrollViewport');
    scrollViewportSize = struct.size;
    scrollViewportDelta = struct['value'];

    struct = _Struct(types, 'GhosttySysImage');
    sysImageSize = struct.size;
    sysImageWidth = struct['width'];
    sysImageHeight = struct['height'];
    sysImageData = struct['data'];
    sysImageDataLen = struct['data_len'];

    struct = _Struct(types, 'GhosttySgrAttribute');
    sgrAttributeSize = struct.size;

    struct = _Struct(types, 'GhosttyTerminalUnknownSequence');
    unknownSequenceSize = struct.size;
    unknownSequenceTag = struct['tag'];
    unknownSequenceValue = struct['value'];

    struct = _Struct(types, 'GhosttyTerminalUnknownStringSequence');
    unknownStringSequenceSize = struct.size;
    unknownStringSequenceTruncated = struct['truncated'];
    unknownStringSequenceContent = struct['content'];

    struct = _Struct(types, 'GhosttyTerminalUnknownOscSequence');
    unknownOscSequenceSize = struct.size;
    unknownOscSequenceTruncated = struct['truncated'];
    unknownOscSequenceContent = struct['content'];
    unknownOscSequenceTerminator = struct['terminator'];

    struct = _Struct(types, 'GhosttyTerminalMemoryUsage');
    terminalMemoryUsageSize = struct.size;
    terminalMemoryUsageCompressionSupported = struct['compression_supported'];
    terminalMemoryUsagePrimaryPages = struct['primary_pages'];
    terminalMemoryUsagePrimaryVirtualBytes = struct['primary_virtual_bytes'];
    terminalMemoryUsagePrimaryResidentBytes = struct['primary_resident_bytes'];
    terminalMemoryUsagePrimaryCompressedPages =
        struct['primary_compressed_pages'];
    terminalMemoryUsagePrimaryCompressedBytes =
        struct['primary_compressed_bytes'];
    terminalMemoryUsagePrimaryImageBytes = struct['primary_image_bytes'];
    terminalMemoryUsageAlternatePages = struct['alternate_pages'];
    terminalMemoryUsageAlternateVirtualBytes =
        struct['alternate_virtual_bytes'];
    terminalMemoryUsageAlternateResidentBytes =
        struct['alternate_resident_bytes'];
    terminalMemoryUsageAlternateCompressedPages =
        struct['alternate_compressed_pages'];
    terminalMemoryUsageAlternateCompressedBytes =
        struct['alternate_compressed_bytes'];
    terminalMemoryUsageAlternateImageBytes = struct['alternate_image_bytes'];

    struct = _Struct(types, 'GhosttyTerminalProgramStatus');
    terminalProgramStatusSize = struct.size;
    terminalProgramStatusState = struct['state'];
    terminalProgramStatusKind = struct['kind'];
    terminalProgramStatusProgress = struct['progress'];
    terminalProgramStatusId = struct['id'];
    terminalProgramStatusApp = struct['app'];
    terminalProgramStatusTitle = struct['title'];
    terminalProgramStatusMessage = struct['message'];

    struct = _Struct(types, 'GhosttyTerminalSemanticPrompt');
    terminalSemanticPromptSize = struct.size;
    terminalSemanticPromptKind = struct['kind'];
    terminalSemanticPromptPromptKind = struct['prompt_kind'];
    terminalSemanticPromptHasExitCode = struct['has_exit_code'];
    terminalSemanticPromptExitCode = struct['exit_code'];
    terminalSemanticPromptCommand = struct['command'];
    terminalSemanticPromptError = struct['error'];
  }
}

/// Packed cell metadata decoded from the artifact's ABI manifest.
///
/// Bit positions are read from [ghostty_type_json].
final class PackedCellLayout._({
  required final int size,
  required final _PackedBit _contentTag,
  required final _PackedBit _contentRgbR,
  required final _PackedBit _contentRgbG,
  required final _PackedBit _contentRgbB,
  required final _PackedBit _styleId,
  required final _PackedBit _wide,
  required final _PackedBit _protected,
  required final _PackedBit _hyperlink,
  required final _PackedBit _semanticContent,
  required final _PackedBit _codepoint,
  required final _PackedBit _codepointGrapheme,
}) {
  factory fromTypes(Map<String, dynamic> types) {
    final descriptor = _requiredMap(types, 'GhosttyCell');
    final cellSize = _positiveInt(descriptor, 'size');
    if (descriptor['kind'] != 'packed' ||
        descriptor['underlying'] != 'u64' ||
        cellSize != PackedCell.size) {
      throw const FormatException(
        'GhosttyCell must use an 8-byte u64 packed representation.',
      );
    }
    final bits = _requiredMap(descriptor, 'bits');
    _checkKeys(bits, const {
      'content_tag',
      'content',
      'style_id',
      'wide',
      'protected',
      'hyperlink',
      'semantic_content',
    }, 'GhosttyCell');
    final contentTag = _scalarBit(
      bits,
      'content_tag',
      'GhosttyCellContentTag',
      cellSize * 8,
    );
    final contentValue = _requiredMap(bits, 'content');
    if (contentValue['kind'] != 'union' ||
        contentValue['tag'] != 'content_tag') {
      throw const FormatException('Invalid GhosttyCell content union.');
    }
    final content = _bit(contentValue, 'content', cellSize * 8);
    final styleId = _scalarBit(
      bits,
      'style_id',
      'GhosttyStyleId',
      cellSize * 8,
    );
    final wide = _scalarBit(bits, 'wide', 'GhosttyCellWide', cellSize * 8);
    final protected = _scalarBit(bits, 'protected', 'bool', cellSize * 8);
    final hyperlink = _scalarBit(bits, 'hyperlink', 'bool', cellSize * 8);
    final semanticContent = _scalarBit(
      bits,
      'semantic_content',
      'GhosttyCellSemanticContent',
      cellSize * 8,
    );
    _validateDisjoint([
      contentTag,
      content,
      styleId,
      wide,
      protected,
      hyperlink,
      semanticContent,
    ], 'GhosttyCell');

    final arms = _requiredMap(contentValue, 'arms');
    _checkKeys(arms, const {
      'CODEPOINT',
      'CODEPOINT_GRAPHEME',
      'BG_COLOR_PALETTE',
      'BG_COLOR_RGB',
    }, 'GhosttyCell content');
    final codepoint = _packedArm(arms, 'CODEPOINT', content, {
      'codepoint': 'u21',
    });
    final codepointGrapheme = _packedArm(arms, 'CODEPOINT_GRAPHEME', content, {
      'codepoint': 'u21',
    });
    _packedArm(arms, 'BG_COLOR_PALETTE', content, {
      'index': 'GhosttyColorPaletteIndex',
    });
    final rgb = _packedArm(arms, 'BG_COLOR_RGB', content, {
      'r': 'u8',
      'g': 'u8',
      'b': 'u8',
    });
    return PackedCellLayout._(
      size: cellSize,
      contentTag: contentTag,
      contentRgbR: rgb['r']!,
      contentRgbG: rgb['g']!,
      contentRgbB: rgb['b']!,
      styleId: styleId,
      wide: wide,
      protected: protected,
      hyperlink: hyperlink,
      semanticContent: semanticContent,
      codepoint: codepoint['codepoint']!,
      codepointGrapheme: codepointGrapheme['codepoint']!,
    );
  }

  // Only specialize single codepoints when the manifest confirms every
  // field used by the constant shifts below.
  late final bool _commonLayout =
      _contentTag.lsb == 0 &&
      _contentTag.width == 2 &&
      _codepoint.lsb == 2 &&
      _styleId.lsb == 26 &&
      _wide.lsb == 42 &&
      _wide.width == 2;

  // All packed readers require these offsets.
  late final bool supportsDirectRead =
      _commonLayout &&
      _codepointGrapheme.lsb == 2 &&
      _protected.lsb == 44 &&
      _hyperlink.lsb == 45 &&
      _semanticContent.lsb == 46 &&
      _semanticContent.width == 2;

  /// Native cells arrive as one 64-bit integer. Web uses [decodeWordsInto].
  @pragma('vm:prefer-inline')
  RawCellData decodeInto(int raw, RawCellData target) =>
      target.._load(this, raw & 0xffffffff, raw >>> 32);

  RawCellData decodeWordsInto(int lo, int hi, RawCellData target) =>
      target.._load(this, lo, hi);
}

// Native and Dart compiled to Wasm can load a whole cell. JS lacks getInt64.
const usesCellAddress = !identical(0, 0.0);

abstract interface class CellMemory() {
  ByteData get view;
  int readBorrowedI64(int addr);
}

/// One reusable reader per iterator. Wasm borrows the row and caches one
/// word across getters. JS copies the row once to avoid checking for detached
/// memory on every 32-bit read.
final class WebCells {
  final CellMemory? memory;
  final ByteData? _copy;
  final Uint8List? bytes;
  new borrowed(CellMemory source) : memory = source, _copy = null, bytes = null;
  new copied(ByteData data)
    : memory = null,
      _copy = data,
      bytes = data.buffer.asUint8List();

  var _offset = -1;
  var _cell = const PackedCell(0);

  ByteData get data => usesCellAddress ? memory!.view : _copy!;

  // A new row or frame can reuse the same address.
  void reset() => _offset = -1;

  @pragma('wasm:prefer-inline')
  void select(int address, int col) {
    if (!usesCellAddress) {
      _offset = col * PackedCell.size;
    } else if (_offset != address) {
      _cell = PackedCell(memory!.readBorrowedI64(address));
      _offset = address;
    }
  }

  PackedCell get _content => usesCellAddress
      ? _cell
      : PackedCell(_copy!.getUint32(_offset, Endian.little));

  // Reading from byte 3 captures bits 26 through 47 in a single JS read.
  int get _jsAttributes => _copy!.getUint32(_offset + 3, Endian.little) >>> 2;

  bool get isDefaultBlank => usesCellAddress
      ? _cell.isDefaultBlank
      : _content.isDefaultBlank &&
            _copy!.getUint32(_offset + 4, Endian.little) == 0;
  int get codepoint => _content.codepoint;
  bool get hasGrapheme => _content.hasGrapheme;
  bool get hasDefaultBackground => usesCellAddress
      ? _cell.hasDefaultBackground
      : _content._bits & 2 == 0 && styleId == 0;
  @pragma('wasm:prefer-inline')
  int get styleId => usesCellAddress ? _cell.styleId : _jsAttributes & 0xffff;
  CellWide get wide => usesCellAddress
      ? _cell.wide
      : CellWide.values[(_jsAttributes >>> 16) & 3];
  bool get isProtected =>
      usesCellAddress ? _cell.isProtected : _jsAttributes & (1 << 18) != 0;
  bool get hasHyperlink =>
      usesCellAddress ? _cell.hasHyperlink : _jsAttributes & (1 << 19) != 0;
  CellSemanticContent get semanticContent => usesCellAddress
      ? _cell.semanticContent
      : CellSemanticContent.fromValue((_jsAttributes >>> 20) & 3);
}

/// A native cell validated by [PackedCellLayout.supportsDirectRead].
extension type const PackedCell(int _bits) {
  static const size = 8;

  bool get isDefaultBlank => _bits == 0;
  // Tags 0 and 1 carry text. Tags 2 and 3 carry background colors.
  int get codepoint => _bits & 2 == 0 ? (_bits >>> 2) & 0x1fffff : 0;
  int get styleId => (_bits >>> 26) & 0xffff;
  CellWide get wide => CellWide.values[(_bits >>> 42) & 3];
  bool get isProtected => _bits & (1 << 44) != 0;
  bool get hasHyperlink => _bits & (1 << 45) != 0;

  @pragma('vm:prefer-inline')
  CellSemanticContent get semanticContent {
    final value = (_bits >>> 46) & 3;
    return value == CellSemanticContent.output.value
        ? .output
        : .fromValue(value);
  }

  bool get hasGrapheme => _bits & 3 == CellContentTag.codepointGrapheme.value;
  bool get hasDefaultBackground => _bits & 2 == 0 && styleId == 0;
}

/// A copy of one cell. Keep the packed bits for less common queries so
/// reading text and style never needs to decode flags or RGB components.
final class RawCellData() {
  late PackedCellLayout _layout;
  var _lo = 0;
  var _hi = 0;

  CellContentTag contentTag = .codepoint;
  var codepoint = 0;
  var styleId = 0;
  CellWide wide = .narrow;

  bool get hasGrapheme => contentTag == .codepointGrapheme;
  bool get hasBackgroundRgb => contentTag == .bgColorRgb;
  bool get isProtected => _read(_layout._protected) != 0;
  bool get hasHyperlink => _read(_layout._hyperlink) != 0;
  CellSemanticContent get semanticContent =>
      .fromValue(_read(_layout._semanticContent));
  int get backgroundR => _read(_layout._contentRgbR);
  int get backgroundG => _read(_layout._contentRgbG);
  int get backgroundB => _read(_layout._contentRgbB);

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  int _read(_PackedBit bit) {
    // Each scalar fits in one word but can straddle the 32-bit boundary.
    final shift = bit.lsb;
    if (shift >= 32) return (_hi >>> (shift - 32)) & bit.mask;
    final low = _lo >>> shift;
    if (shift + bit.width <= 32) return low & bit.mask;
    return (low | (_hi << (32 - shift))) & bit.mask;
  }

  @pragma('vm:prefer-inline')
  void _load(PackedCellLayout layout, int lo, int hi) {
    _layout = layout;
    _lo = lo;
    _hi = hi;
    if ((lo & 3) == CellContentTag.codepoint.value && layout._commonLayout) {
      contentTag = .codepoint;
      codepoint = (lo >>> 2) & 0x1fffff;
      // The low six style bits end the first word.
      styleId = (lo >>> 26) | ((hi & 0x3ff) << 6);
      wide = .fromValue((hi >>> 10) & 3);
      return;
    }
    contentTag = .fromValue(_read(layout._contentTag));
    codepoint = switch (contentTag) {
      .codepoint => _read(layout._codepoint),
      .codepointGrapheme => _read(layout._codepointGrapheme),
      .bgColorPalette || .bgColorRgb => 0,
    };
    styleId = _read(layout._styleId);
    wide = .fromValue(_read(layout._wide));
  }
}

/// Typed accessor for a single struct's layout from the JSON.
final class _Struct._fromDescriptor(
  Map<String, dynamic> descriptor,
  String name,
) {
  final int size = _requireStruct(descriptor, name);
  final Map<String, dynamic> _fields = _requiredMap(descriptor, 'fields');

  new(Map<String, dynamic> types, String name)
    : this._fromDescriptor(_requiredMap(types, name), name);

  int operator [](String field) =>
      _requiredNonNegativeInt(_requiredMap(_fields, field), 'offset', field);
}
