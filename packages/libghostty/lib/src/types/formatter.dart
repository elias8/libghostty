import 'package:meta/meta.dart';

/// Extra terminal and screen state to include in formatted output.
///
/// Controls which additional state beyond cell content is emitted when
/// formatting as VT. All options default to false. Has no effect on plain text
/// or HTML output.
///
/// ```dart
/// final formatter = terminal.createFormatter(
///   format: FormatterFormat.vt,
///   extra: const FormatterExtra(cursor: true, modes: true),
/// );
/// ```
@immutable
final class const FormatterExtra({
  /// Emit the 256-color palette using OSC 4 sequences.
  final bool palette = false,

  /// Emit terminal modes that differ from their defaults using CSI h/l.
  final bool modes = false,

  /// Emit scrolling region state using DECSTBM and DECSLRM sequences.
  final bool scrollingRegion = false,

  /// Emit tabstop positions by clearing all tabs and setting each one.
  final bool tabstops = false,

  /// Emit the present working directory using OSC 7.
  final bool pwd = false,

  /// Emit keyboard modes such as ModifyOtherKeys.
  final bool keyboard = false,

  /// Emit cursor position using CUP (CSI H).
  final bool cursor = false,

  /// Emit current SGR style state based on the cursor's active style.
  final bool style = false,

  /// Emit current hyperlink state using OSC 8 sequences.
  final bool hyperlink = false,

  /// Emit character protection mode using DECSCA.
  final bool protection = false,

  /// Emit Kitty keyboard protocol state using CSI > u and CSI = sequences.
  final bool kittyKeyboard = false,

  /// Emit character set designations and invocations.
  final bool charsets = false,
}) {
  /// All extras enabled.
  const new all()
    : this(
        palette: true,
        modes: true,
        scrollingRegion: true,
        tabstops: true,
        pwd: true,
        keyboard: true,
        cursor: true,
        style: true,
        hyperlink: true,
        protection: true,
        kittyKeyboard: true,
        charsets: true,
      );

  @override
  int get hashCode => Object.hash(
    palette,
    modes,
    scrollingRegion,
    tabstops,
    pwd,
    keyboard,
    cursor,
    style,
    hyperlink,
    protection,
    kittyKeyboard,
    charsets,
  );

  @override
  bool operator ==(Object other) =>
      other is FormatterExtra &&
      other.palette == palette &&
      other.modes == modes &&
      other.scrollingRegion == scrollingRegion &&
      other.tabstops == tabstops &&
      other.pwd == pwd &&
      other.keyboard == keyboard &&
      other.cursor == cursor &&
      other.style == style &&
      other.hyperlink == hyperlink &&
      other.protection == protection &&
      other.kittyKeyboard == kittyKeyboard &&
      other.charsets == charsets;
}
