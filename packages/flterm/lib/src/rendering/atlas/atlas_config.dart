import 'dart:ui' show FontWeight;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:meta/meta.dart';

import '../../foundation.dart';

@immutable
class const AtlasConfig._({
  required final double fontSize,
  required final String fontFamily,
  required final FontWeight fontWeight,
  required final List<String> fontFamilyFallback,
  required final CellMetrics metrics,
  required final double devicePixelRatio,
}) {
  new({
    required double fontSize,
    required String fontFamily,
    required FontWeight fontWeight,
    required List<String> fontFamilyFallback,
    required CellMetrics metrics,
    required double devicePixelRatio,
  }) : this._(
         fontSize: fontSize,
         fontFamily: fontFamily,
         fontWeight: fontWeight,
         fontFamilyFallback: List.unmodifiable(fontFamilyFallback),
         metrics: metrics,
         devicePixelRatio: devicePixelRatio,
       );

  factory fromTheme({
    required TerminalTheme theme,
    required CellMetrics metrics,
    required double devicePixelRatio,
  }) {
    return AtlasConfig(
      fontSize: theme.fontSize,
      fontWeight: theme.fontWeight,
      fontFamily: theme.fontFamily,
      fontFamilyFallback: theme.fontFamilyFallback,
      metrics: metrics,
      devicePixelRatio: devicePixelRatio,
    );
  }

  @override
  int get hashCode => Object.hash(
    fontSize,
    fontWeight,
    fontFamily,
    Object.hashAll(fontFamilyFallback),
    metrics,
    devicePixelRatio,
  );

  @override
  bool operator ==(Object other) =>
      other is AtlasConfig &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.fontFamily == fontFamily &&
      listEquals(other.fontFamilyFallback, fontFamilyFallback) &&
      other.metrics == metrics &&
      other.devicePixelRatio == devicePixelRatio;

  AtlasConfig copyWith({
    double? fontSize,
    FontWeight? fontWeight,
    String? fontFamily,
    List<String>? fontFamilyFallback,
    CellMetrics? metrics,
    double? devicePixelRatio,
  }) {
    return AtlasConfig(
      fontSize: fontSize ?? this.fontSize,
      fontWeight: fontWeight ?? this.fontWeight,
      fontFamily: fontFamily ?? this.fontFamily,
      fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
      metrics: metrics ?? this.metrics,
      devicePixelRatio: devicePixelRatio ?? this.devicePixelRatio,
    );
  }
}
