import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

/// Colors copied from the website (src/design-system/tokens.css).
class AppColors {
  static const violet = Color(0xFF3D2645);
  static const plum = Color(0xFF832161);
  static const magenta = Color(0xFFDA4167);
  static const ghost = Color(0xFFF0EFF4);
}

/// Meanings the Material scheme has no color for. Readable as small text on cards in both modes.
extension AppScheme on ColorScheme {
  Color get success => brightness == Brightness.dark ? const Color(0xFF5CC79B) : const Color(0xFF17704F);
}

ThemeData buildTheme(Brightness brightness, {bool webFonts = true}) {
  final dark = brightness == Brightness.dark;
  final surface = dark ? const Color(0xFF221826) : Colors.white;
  final line = dark ? const Color(0xFF3A2C40) : const Color(0xFFE6E2EB);
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.plum, brightness: brightness).copyWith(
    primary: dark ? const Color(0xFFE07AB4) : AppColors.plum,
    onPrimary: dark ? const Color(0xFF17101C) : Colors.white,
    secondary: dark ? const Color(0xFFF06A8A) : AppColors.magenta,
    surface: surface,
    onSurface: dark ? AppColors.ghost : AppColors.violet,
    onSurfaceVariant: dark ? const Color(0xFFC9BFD0) : const Color(0xFF5E4E66),
    outline: dark ? const Color(0xFF4A3A52) : const Color(0xFFD5CFDC),
    outlineVariant: line,
    error: dark ? const Color(0xFFFF8A9B) : const Color(0xFFC62E4A),
    onError: dark ? const Color(0xFF17101C) : Colors.white,
    // selected tabs and segments, in the brand's plum instead of the generated pink
    secondaryContainer: dark ? const Color(0xFF4F2744) : const Color(0xFFF3E0EB),
    onSecondaryContainer: dark ? const Color(0xFFF7D9E9) : AppColors.plum,
    surfaceContainerLow: surface,
    surfaceContainer: surface,
    surfaceContainerHigh: surface,
  );

  var text = ThemeData(brightness: brightness).textTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      );
  if (webFonts) {
    // DM Sans for text, Sora for headings, as on the website.
    text = GoogleFonts.dmSansTextTheme(text);
    TextStyle sora(TextStyle? s) => GoogleFonts.sora(textStyle: s, fontWeight: FontWeight.w700);
    text = text.copyWith(
      headlineMedium: sora(text.headlineMedium),
      headlineSmall: sora(text.headlineSmall),
      titleLarge: sora(text.titleLarge),
    );
  }

  final radius = BorderRadius.circular(12);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: color, width: width));

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF17101C) : AppColors.ghost,
    textTheme: text,
    appBarTheme: AppBarTheme(
      // the bar is transparent, so say which status bar icons can be read on it
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      backgroundColor: Colors.transparent,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      // the sizes of the text theme are only filled in later, so the bar needs its own
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 22),
    ),
    cardTheme: CardThemeData(
      color: surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: line)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: border(scheme.outline),
      enabledBorder: border(scheme.outline),
      focusedBorder: border(scheme.primary, 2),
      errorMaxLines: 3,
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      side: BorderSide(color: scheme.outline),
      checkmarkColor: scheme.onPrimary,
      color: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? scheme.primary : surface),
      labelStyle: text.labelLarge?.copyWith(
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurface,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
  );
}
