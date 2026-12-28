import 'package:material_ui/material_ui.dart';

/// The colours of the Signova poster.
abstract final class SignovaColors {
  static const navy = Color(0xFF002060); // main colour: panel, headings, main buttons
  static const cyan = Color(0xFF45D0E8); // only for what is live right now
  static const teal = Color(0xFF156082); // small icons and links on white

  static const page = Color(0xFFF3F6FA);
  static const surface = Color(0xFFFFFFFF);
  static const line = Color(0xFFD5DEE9);
  static const ink = Color(0xFF0B1B3A);
  static const quiet = Color(0xFF4A5B78); // less important text

  static const good = Color(0xFF17704A);
  static const warnBack = Color(0xFFFFF0D0);
  static const warnText = Color(0xFF6B3F00);
  static const bad = Color(0xFFB3261E);
  static const badBack = Color(0xFFFDEAE8);
}

const _font = 'Atkinson Hyperlegible Next';

/// Numbers that change must not make the text around them jump.
const steadyNumbers = [FontFeature.tabularFigures()];

ThemeData signovaTheme() {
  const c = SignovaColors.ink;
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: SignovaColors.navy,
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFDCE6F7),
    onPrimaryContainer: SignovaColors.navy,
    secondary: SignovaColors.teal,
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFDDEDF4),
    onSecondaryContainer: SignovaColors.navy,
    error: SignovaColors.bad,
    onError: Colors.white,
    errorContainer: SignovaColors.badBack,
    onErrorContainer: SignovaColors.bad,
    surface: SignovaColors.surface,
    onSurface: SignovaColors.ink,
    onSurfaceVariant: SignovaColors.quiet,
    outline: Color(0xFF7A8AA3),
    outlineVariant: SignovaColors.line,
    surfaceContainerHighest: Color(0xFFE8EEF5),
    surfaceContainerHigh: Color(0xFFEEF2F8),
    surfaceContainer: Color(0xFFF3F6FA),
    surfaceContainerLow: SignovaColors.surface,
    surfaceContainerLowest: SignovaColors.surface,
    inverseSurface: SignovaColors.ink,
    onInverseSurface: Colors.white,
    inversePrimary: SignovaColors.cyan,
    surfaceTint: Colors.transparent,
  );
  TextStyle text(double size, FontWeight weight, {double height = 1.35, Color color = c}) =>
      TextStyle(fontFamily: _font, fontSize: size, fontWeight: weight, height: height, color: color);

  const button = Size(64, 52);
  final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final buttonText = text(16, FontWeight.w600, height: 1.2);

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: _font,
    scaffoldBackgroundColor: SignovaColors.page,
    splashFactory: InkSparkle.splashFactory,
    textTheme: TextTheme(
      headlineMedium: text(26, FontWeight.w800, height: 1.2),
      titleLarge: text(21, FontWeight.w800, height: 1.25),
      titleMedium: text(17, FontWeight.w600),
      titleSmall: text(15, FontWeight.w600),
      bodyLarge: text(16, FontWeight.w400, height: 1.45),
      bodyMedium: text(15, FontWeight.w400, height: 1.45),
      bodySmall: text(14, FontWeight.w400, height: 1.4, color: SignovaColors.quiet),
      labelLarge: buttonText,
      labelMedium: text(13, FontWeight.w600, height: 1.3),
      labelSmall: text(12, FontWeight.w600, height: 1.3),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: SignovaColors.page,
      foregroundColor: SignovaColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text(21, FontWeight.w800, height: 1.25),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: button, shape: buttonShape, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: button,
        shape: buttonShape,
        textStyle: buttonText,
        side: const BorderSide(color: Color(0xFF7A8AA3)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), shape: buttonShape, textStyle: buttonText),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
    dividerTheme: const DividerThemeData(color: SignovaColors.line, thickness: 1, space: 1),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 20),
      minVerticalPadding: 12,
      iconColor: SignovaColors.teal,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: SignovaColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF7A8AA3)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFF7A8AA3)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: SignovaColors.surface,
      indicatorColor: const Color(0xFFDCE6F7),
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(text(13, FontWeight.w600, height: 1.2)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: SignovaColors.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: SignovaColors.ink,
      contentTextStyle: text(15, FontWeight.w400, color: Colors.white),
      actionTextColor: SignovaColors.cyan,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(48, 48),
        textStyle: text(15, FontWeight.w600, height: 1.2),
        backgroundColor: SignovaColors.surface,
        selectedBackgroundColor: const Color(0xFFDCE6F7),
        selectedForegroundColor: SignovaColors.navy,
        side: const BorderSide(color: SignovaColors.line),
      ),
    ),
    switchTheme: SwitchThemeData(trackOutlineColor: const WidgetStatePropertyAll(Color(0xFF7A8AA3))),
    sliderTheme: const SliderThemeData(showValueIndicator: ShowValueIndicator.never),
  );
}
