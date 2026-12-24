import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Colours from docs/DESIGN.md. Black acts, red records or deletes, green
/// confirms. Greys only support them.
abstract final class Palette {
  static const black = Color(0xFF000000);
  static const red = Color(0xFFD70015);
  static const green = Color(0xFF1F7A36);
  static const mint = Color(0xFFE6F4EA);
  static const gray = Color(0xFF636366);
  static const fill = Color(0xFFE9E9EE);
  static const background = Color(0xFFF2F2F7);
  static const line = Color(0xFFD8D8DD);
}

/// Slides and sheets: quick to start, soft to stop.
const appCurve = Cubic(.32, .72, 0, 1);

/// Inter at any size and weight.
TextStyle inter(
  double size, {
  double weight = 400,
  Color color = Palette.black,
  double height = 1.35,
}) => TextStyle(
  fontFamily: 'Inter',
  fontSize: size,
  height: height,
  color: color,
  letterSpacing: size * (size >= 24 ? -.026 : -.012),
  fontVariations: [
    FontVariation('wght', weight),
    FontVariation('opsz', size.clamp(14, 32)),
  ],
  fontFeatures: const [FontFeature.tabularFigures()],
);

ThemeData buildTheme() => ThemeData(
  colorScheme: const ColorScheme.light(
    primary: Palette.black,
    secondary: Palette.green,
    error: Palette.red,
    onSurface: Palette.black,
    onSurfaceVariant: Palette.gray,
    outlineVariant: Palette.line,
  ),
  scaffoldBackgroundColor: Palette.background,
  fontFamily: 'Inter',
  splashFactory: NoSplash.splashFactory,
  highlightColor: Colors.transparent,
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: Palette.black,
    selectionHandleColor: Palette.black,
    selectionColor: Palette.line,
  ),
);

const darkStatusIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
);
const lightStatusIcons = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.light,
);
