/// Terminal emulation for Dart.
///
/// Pass program output to [Terminal.write]. Use [Formatter] to extract text,
/// [RenderState] to draw the screen, and [Search] to find text in scrollback.
///
/// On the web, await [initializeForWeb] before creating a terminal.
/// Call `dispose()` on the resources you create when you finish using them.
/// Look up cells and images again after changing the terminal.
library;

export 'package:listen/listen.dart' show Listenable;

export 'src/api/build_info.dart' show LibGhosttyBuildInfo;
export 'src/api/color.dart'
    show
        colorContrast,
        colorLuminance,
        colorPerceivedLuminance,
        defaultColorPalette,
        generateColorPalette,
        parseColor,
        parsePaletteEntry,
        parseX11ColorName,
        x11ColorNames;
export 'src/api/encode.dart'
    show ColorSchemeReportEncode, FocusEventEncode, SizeReportStyleEncode;
export 'src/api/key/kitty_key_flags.dart' show KittyKeyFlags;
export 'src/api/key/mods.dart' show Mods;
export 'src/api/osc_parser.dart' show OscCommand, OscParser;
export 'src/api/paste.dart' show pasteEncode, pasteIsSafe;
export 'src/api/sgr_parser.dart' show SgrParser;
export 'src/api/sys.dart' show LibGhostty, LogCallback;
export 'src/api/terminal/terminal.dart'
    show
        CellIterator,
        DirtyState,
        Formatter,
        GridRef,
        KeyEncoder,
        KeyEvent,
        KittyGraphics,
        KittyImage,
        MouseEncoder,
        MouseEvent,
        RenderState,
        RowIterator,
        RowSelectionRange,
        Search,
        Selection,
        SelectionGesture,
        SelectionGestureBehaviors,
        SelectionGestureEvent,
        SelectionGestureGeometry,
        SelectionGestureState,
        SnapshotDecoder,
        SnapshotImageProgress,
        SnapshotPageProgress,
        SnapshotProgress,
        Terminal,
        TrackedGridRef;
export 'src/api/terminal/terminal_mode.dart' show TerminalMode;
export 'src/api/unicode.dart' show unicodeCodepointWidth, unicodeGraphemeWidth;
export 'src/bindings/bindings.dart' show initializeForWeb;
export 'src/generated/libghostty_enums.g.dart'
    show
        CellSemanticContent,
        CellWide,
        ClipboardLocation,
        ClipboardReadResult,
        ClipboardWriteResult,
        ColorScheme,
        CursorStyle,
        FocusEvent,
        FormatterFormat,
        ImageLayer,
        Key,
        KeyAction,
        KittyImageCompression,
        KittyImageFormat,
        ModeReportState,
        MouseAction,
        MouseButton,
        MouseShape,
        MouseTrackingMode,
        OptionAsAlt,
        OscCommandType,
        OscTerminator,
        PasteSource,
        PointTag,
        ProgramStatusKind,
        ProgramStatusState,
        RenderStateKittyPlacementKind,
        RowSemanticPrompt,
        SearchScroll,
        SearchStatus,
        SelectionAdjust,
        SelectionGestureAutoscroll,
        SelectionGestureBehavior,
        SelectionOrder,
        SemanticPromptKind,
        SemanticPromptPromptKind,
        SgrAttributeTag,
        SgrUnderline,
        SizeReportStyle,
        SysLogLevel,
        TerminalCompressionMode,
        TerminalCompressionResult,
        TerminalProgressState,
        TerminalScreen,
        TerminalUnknownSequenceTag;
export 'src/types/aliases.dart'
    show
        ClipboardReadCallback,
        ClipboardWriteCallback,
        ContinuationWriter,
        DesktopNotificationCallback,
        PngDecoder,
        SysLogCallback,
        SysRandomSecureCallback,
        TerminalProgramStatusCallback,
        TerminalProgressCallback,
        TerminalSemanticPromptCallback,
        TerminalUnknownSequenceCallback,
        ValueGetter,
        ValueSetter,
        VoidCallback;
export 'src/types/types.dart'
    show
        CellColor,
        ClipboardContent,
        ClipboardReadReply,
        ClipboardReadRequest,
        ClipboardWrite,
        DecodedImage,
        DefaultColor,
        DesktopNotification,
        DeviceAttributesPrimary,
        DeviceAttributesResponse,
        DeviceAttributesSecondary,
        DeviceAttributesTertiary,
        FormatterExtra,
        InvalidValueException,
        IoException,
        KittyPlacement,
        KittyPlacementRenderInfo,
        LibGhosttyException,
        LimitExceededException,
        MimePaste,
        MouseEncoderSize,
        MouseFormat,
        NamedColor,
        NoValueException,
        OptimizeMode,
        OutOfMemoryException,
        OutOfSpaceException,
        PaletteColor,
        PasteReader,
        PasteRequest,
        PasteSink,
        Position,
        RejectedException,
        RenderOverscan,
        RenderRowId,
        RenderStateCursor,
        RenderedKittyPlacement,
        RgbColor,
        Scrollbar,
        SgrAttribute,
        Style,
        TerminalColors,
        TerminalGeometry,
        TerminalMemoryUsage,
        TerminalProgramStatus,
        TerminalProgress,
        TerminalResizeWindowGrid,
        TerminalSemanticPrompt,
        TerminalSizeInfo,
        TerminalUnknownSequence,
        TextPaste,
        UnknownResultException,
        UnsupportedException,
        X11ColorName;
