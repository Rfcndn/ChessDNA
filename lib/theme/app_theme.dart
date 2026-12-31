import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';

/// Spacing shared by all screens. Nothing has rounded corners: the app is
/// built from the squares of a board.
class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double xl = 24;
}

/// The two typefaces. Both are variable fonts, whose weight Flutter only
/// changes through [TextStyle.fontVariations]; a plain `fontWeight` smears
/// the regular letters instead. So weights are always set here.
class AppText {
  static const String bodyFamily = 'Sofia Sans';
  static const String displayFamily = 'Sofia Sans Condensed';

  /// Reading text.
  static TextStyle body(double size,
          {int weight = 400,
          Color? color = AppColors.textPrimary,
          double height = 1.35}) =>
      _style(bodyFamily, size, weight, color, height);

  /// Titles, numbers and names: narrow and heavy, as on a tournament board.
  static TextStyle display(double size,
          {int weight = 800,
          Color? color = AppColors.textPrimary,
          double height = 1.05}) =>
      _style(displayFamily, size, weight, color, height);

  static TextStyle _style(String family, double size, int weight, Color? color,
          double height) =>
      TextStyle(
        fontFamily: family,
        fontSize: size,
        fontWeight: FontWeight.w400,
        fontVariations: [FontVariation('wght', weight.toDouble())],
        fontFeatures: AppTheme.tabular,
        letterSpacing: 0,
        height: height,
        color: color,
      );
}

extension Weight on TextStyle {
  /// This style in another weight of the variable font.
  TextStyle weight(int value) =>
      copyWith(fontVariations: [FontVariation('wght', value.toDouble())]);
}

class AppTheme {
  /// Digits of equal width, for ratings, clocks and scores that sit in
  /// columns or change in place.
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static final ThemeData theme = _build();

  static ThemeData _build() {
    const scheme = ColorScheme.light(
      primary: AppColors.green,
      onPrimary: AppColors.onGreen,
      secondary: AppColors.greenLight,
      onSecondary: AppColors.onGreen,
      surface: AppColors.background,
      onSurface: AppColors.textPrimary,
      onSurfaceVariant: AppColors.textSecondary,
      surfaceContainerHighest: AppColors.surfaceHigh,
      outline: AppColors.outline,
      outlineVariant: AppColors.outline,
      error: AppColors.error,
      onError: Colors.white,
    );

    const square = RoundedRectangleBorder();
    UnderlineInputBorder inputBorder(Color color) => UnderlineInputBorder(
        borderRadius: BorderRadius.zero,
        borderSide: BorderSide(color: color, width: 2));
    final button = AppText.display(20, weight: 700, color: null, height: 1.1);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      fontFamily: AppText.bodyFamily,
      primaryColor: AppColors.green,
      scaffoldBackgroundColor: AppColors.background,
      dividerColor: AppColors.outline,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.green,
        foregroundColor: AppColors.onGreen,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        centerTitle: false,
        titleSpacing: 0,
        // White status bar icons on the green bar, dark ones on the white
        // bottom of the screen.
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: AppColors.background,
          systemNavigationBarIconBrightness: Brightness.dark,
        ),
        iconTheme: const IconThemeData(color: AppColors.onGreen),
        titleTextStyle: AppText.display(25, color: AppColors.onGreen),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        shape: square,
        titleTextStyle: AppText.display(26),
        contentTextStyle: AppText.body(15, color: AppColors.textSecondary),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.background,
        surfaceTintColor: Colors.transparent,
        shape: square,
        dragHandleColor: AppColors.outline,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.textPrimary,
        actionTextColor: AppColors.yellow,
        contentTextStyle: AppText.body(15, color: Colors.white),
        shape: square,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.background,
        surfaceTintColor: Colors.transparent,
        shape: square,
        textStyle: AppText.body(16),
        labelTextStyle: WidgetStatePropertyAll(AppText.body(16)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.green,
          foregroundColor: AppColors.onGreen,
          disabledBackgroundColor: AppColors.surfaceHigh,
          disabledForegroundColor: AppColors.textMuted,
          minimumSize: const Size(0, 52),
          shape: square,
          textStyle: button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.textPrimary, width: 2),
          minimumSize: const Size(0, 52),
          shape: square,
          textStyle: button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          minimumSize: const Size(0, 48),
          shape: square,
          textStyle: AppText.body(16, weight: 700, color: null),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        hintStyle: AppText.body(16, color: AppColors.textMuted),
        labelStyle: AppText.body(16, color: AppColors.textSecondary),
        errorStyle: AppText.body(14, color: AppColors.error),
        border: inputBorder(AppColors.green),
        enabledBorder: inputBorder(AppColors.green),
        disabledBorder: inputBorder(AppColors.outline),
        focusedBorder: inputBorder(AppColors.green),
        errorBorder: inputBorder(AppColors.error),
        focusedErrorBorder: inputBorder(AppColors.error),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        titleTextStyle: AppText.body(17, weight: 700),
        subtitleTextStyle: AppText.body(14, color: AppColors.textSecondary),
        iconColor: AppColors.textPrimary,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.green,
        linearTrackColor: AppColors.surfaceHigh,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: const BoxDecoration(color: AppColors.textPrimary),
        textStyle: AppText.body(14, color: Colors.white),
      ),
      textTheme: TextTheme(
        displaySmall: AppText.display(46, weight: 900, height: 0.95),
        headlineMedium: AppText.display(32),
        headlineSmall: AppText.display(27),
        titleLarge: AppText.display(26),
        titleMedium: AppText.display(22),
        titleSmall: AppText.body(16, weight: 700, height: 1.2),
        bodyLarge: AppText.body(17, height: 1.4),
        bodyMedium: AppText.body(15),
        bodySmall: AppText.body(14, color: AppColors.textSecondary),
        labelLarge: AppText.body(16, weight: 700),
        labelMedium: AppText.body(14, weight: 600),
        labelSmall: AppText.body(13, weight: 600),
      ),
    );
  }
}
