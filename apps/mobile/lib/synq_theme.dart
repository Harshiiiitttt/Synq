import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const cobalt = Color(0xff205bea);
const emerald = Color(0xff10b981);
const pill = BorderRadius.all(Radius.circular(999));
const figures = [FontFeature.tabularFigures()];

Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

extension SynqContext on BuildContext {
  SynqColors get colors => SynqColors(Theme.of(this).brightness);
}

class SynqColors {
  const SynqColors(this.brightness);
  final Brightness brightness;
  bool get dark => brightness == Brightness.dark;
  Color get radar => dark ? const Color(0xff0c111b) : const Color(0xfff4f7fc);
  Color get ring => dark ? const Color(0xff1c263b) : const Color(0xffdce4f2);
  Color get sheet => dark ? const Color(0xff121824) : app;
  Color get chip => dark ? const Color(0xff161e2e) : app;
  Color get chipBorder => dark ? const Color(0xff243047) : border;
  Color get secondary => dark ? const Color(0xff1b2436) : subtle;
  Color get secondaryBorder => dark ? const Color(0xff26324a) : border;
  Color get app => dark ? const Color(0xff10151e) : Colors.white;
  Color get subtle => dark ? const Color(0xff18202e) : const Color(0xfff3f5f9);
  Color get active => dark ? const Color(0xff131d33) : const Color(0xfff5f8ff);
  Color get activeBorder =>
      dark ? const Color(0xff233761) : const Color(0xffdce7ff);
  Color get speed => dark ? const Color(0xff141b26) : const Color(0xfff6f8fc);
  Color get speedBorder =>
      dark ? const Color(0xff232d3f) : const Color(0xffe6ecf5);
  Color get border => dark ? const Color(0xff1f2937) : const Color(0xffe5e9f0);
  Color get ink => dark ? const Color(0xfff1f5f9) : const Color(0xff0f172a);
  Color get muted => dark ? const Color(0xff94a3b8) : const Color(0xff64748b);
  Color get accent => dark ? const Color(0xff3b82f6) : cobalt;
  Color get batch => dark ? const Color(0xff1e293b) : const Color(0xff0f172a);
  TextStyle text(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
    bool mono = false,
  }) => TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    fontFamily: mono ? 'monospace' : null,
    fontFeatures: figures,
  );

  SystemUiOverlayStyle get system =>
      (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
      );

  ThemeData get theme {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: cobalt,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: Colors.white,
          surface: app,
          onSurface: ink,
          outlineVariant: border,
        );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: app,
      fontFamily: 'Roboto',
      dividerColor: border,
      dividerTheme: DividerThemeData(color: border, thickness: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: app,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: system,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: app,
        surfaceTintColor: Colors.transparent,
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          side: BorderSide(color: border),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }
}
