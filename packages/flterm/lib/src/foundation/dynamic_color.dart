import 'dart:ui';

import 'package:meta/meta.dart';

/// A fixed color or a color taken from the cell being painted.
///
/// For example, swap the cell's foreground and background to keep the
/// character readable under a block cursor.
///
/// ```dart
/// const cursor = CursorTheme(
///   color: DynamicColor.cellForeground(),
///   textColor: DynamicColor.cellBackground(),
/// );
/// ```
@immutable
sealed class const DynamicColor() {
  /// Resolves to the cell's own background at paint time.
  const factory cellBackground() = _CellBackground;

  /// Resolves to the cell's own foreground at paint time.
  const factory cellForeground() = _CellForeground;

  /// A fixed RGB color.
  const factory fixed(Color color) = _FixedColor;

  /// The [Color] passed to [DynamicColor.fixed], or null for a cell color.
  Color? get fixedColor => null;

  /// Resolves this color against the given cell's foreground and background.
  Color resolve({
    required Color cellForeground,
    required Color cellBackground,
  }) => switch (this) {
    _CellForeground() => cellForeground,
    _CellBackground() => cellBackground,
    _FixedColor(:final color) => color,
  };

  @override
  int get hashCode => Object.hash(runtimeType, fixedColor);

  @override
  bool operator ==(Object other) =>
      other is DynamicColor &&
      runtimeType == other.runtimeType &&
      fixedColor == other.fixedColor;

  @override
  String toString() => switch (this) {
    _CellForeground() => 'DynamicColor.cellForeground()',
    _CellBackground() => 'DynamicColor.cellBackground()',
    _FixedColor(:final color) => 'DynamicColor.fixed($color)',
  };
}

final class const _CellBackground() extends DynamicColor;

final class const _CellForeground() extends DynamicColor;

final class const _FixedColor(final Color color) extends DynamicColor {
  @override
  Color get fixedColor => color;
}
