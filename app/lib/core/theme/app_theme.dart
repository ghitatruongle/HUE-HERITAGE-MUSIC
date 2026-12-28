import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double page = 16;
}

class AppRadius {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 14;
  static const double xl = 20;
}

class AppMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 350);
  static const Duration entrance = Duration(milliseconds: 380);
  static const Curve standard = Curves.easeInOut;
  static const Curve emphasized = Curves.easeOutCubic;
  static const double staggerInterval = 0.08;
}

class AppAlpha {
  static const double hover = 0.08;
  static const double selected = 0.14;
  static const double overlay = 0.40;
  static const double scrim = 0.54;
}

class AppElevation {
  static List<BoxShadow> card(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
        blurRadius: 10,
        offset: const Offset(0, 3),
      ),
    ];
  }
}

enum AppStatusKind { success, warning, danger, info }

class AppTheme {
  static const String displayFontFamily = 'PlayfairDisplay';
  static const String bodyFontFamily = 'BeVietnamPro';
  static const String monoFontFamily = 'JetBrainsMono';

  static const Color primaryPurple = Color(0xFF603953);
  static const Color primaryPurpleLight = Color(0xFF7B4A8B);
  static const Color primaryPurpleGlow = Color(0xFFE9C3DB);
  static const Color deepPurple = Color(0xFF33193D);
  static const Color imperialGold = Color(0xFFD9B552);
  static const Color imperialGoldInk = Color(0xFF624A00);
  static const Color gradientAccentGold = Color(0xFFF6E3A1);
  static const Color recordDiscDark = Color(0xFF1B0E33);

  static Color goldReadable(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? imperialGold : imperialGoldInk;
  }
  static const Color amberGold = Color(0xFFF0A82E);
  static const Color amberGoldInk = Color(0xFF805100);
  static const Color emeraldGreen = Color(0xFF0D5C52);
  static const Color emeraldBright = Color(0xFF3CC8AE);

  static const Color statusSuccess = Color(0xFF146C43);
  static const Color statusWarning = Color(0xFF92400E);
  static const Color statusDanger = Color(0xFFB91C1C);
  static const Color statusInfo = Color(0xFF1D58C4);

  static const Color statusSuccessDark = Color(0xFF4ADE80);
  static const Color statusWarningDark = Color(0xFFFBBF24);
  static const Color statusDangerDark = Color(0xFFF87171);
  static const Color statusInfoDark = Color(0xFF60A5FA);

  static Color amberGoldReadable(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? amberGold : amberGoldInk;
  }

  static Color emeraldReadable(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? emeraldBright : emeraldGreen;
  }

  static Color statusReadable(BuildContext context, AppStatusKind kind) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (kind) {
      AppStatusKind.success => isDark ? statusSuccessDark : statusSuccess,
      AppStatusKind.warning => isDark ? statusWarningDark : statusWarning,
      AppStatusKind.danger => isDark ? statusDangerDark : statusDanger,
      AppStatusKind.info => isDark ? statusInfoDark : statusInfo,
    };
  }

  static const Color chartUserDark = Color(0xFF7DD3FC);
  static const Color chartUserLight = Color(0xFF2563EB);

  static const Color darkBg = Color(0xFF1D191F);
  static const Color darkSurface = Color(0xFF241F26);
  static const Color darkSurfaceVariant = Color(0xFF302830);
  static const Color darkBorder = Color(0xFF3A323F);
  static const Color darkTextPrimary = Color(0xFFF4EFEA);
  static const Color darkTextSecondary = Color(0xFFC8BCC4);

  static const Color lightBg = Color(0xFFFBF8F2);
  static const Color lightSurface = Color(0xFFFFFDF9);
  static const Color lightSurfaceVariant = Color(0xFFF3EEE5);
  static const Color lightBorder = Color(0xFFDFD7CA);
  static const Color lightTextPrimary = Color(0xFF28202B);
  static const Color lightTextSecondary = Color(0xFF5E5563);

  static const Color lyricsParchmentLight = Color(0xFFFAF6EE);
  static const Color lyricsParchmentBorderLight = Color(0xFFE5DCC6);
  static const Color lyricsSurfaceDark = Color(0xFF1A161D);

  static Color lyricsSurface(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? lyricsSurfaceDark : lyricsParchmentLight;
  }

  static Color lyricsBorder(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? darkBorder : lyricsParchmentBorderLight;
  }

  static const List<Color> featureAccentsLight = [
    Color(0xFF0D5C52),
    Color(0xFF1D5C54),
    primaryPurple,
    Color(0xFF2F5284),
    Color(0xFF7A5B00),
    Color(0xFF8C3258),
    Color(0xFF5D4037),
    Color(0xFF4E606B),
  ];

  static const List<Color> featureAccentsDark = [
    Color(0xFF4DD0C4),
    emeraldBright,
    primaryPurpleGlow,
    Color(0xFF8AAEE6),
    imperialGold,
    Color(0xFFDE88B0),
    Color(0xFFC29988),
    Color(0xFFA0B0BA),
  ];

  static Color featureAccent(BuildContext context, int index) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final list = isDark ? featureAccentsDark : featureAccentsLight;
    return list[index.clamp(0, list.length - 1)];
  }

  static const List<Color> brandGradientColors = [
    Color(0xFF26122E),
    Color(0xFF391D45),
    Color(0xFF4A2659),
  ];
  static const List<Color> brandGradientColorsLight = [
    Color(0xFF33193D),
    Color(0xFF492557),
    Color(0xFF603953),
  ];
  static const LinearGradient brandGradient = LinearGradient(
    colors: brandGradientColors,
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static LinearGradient brandGradientOf(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LinearGradient(
      colors: isDark ? brandGradientColors : brandGradientColorsLight,
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );
  }

  static TextTheme _buildTextTheme(Color textPrimary, Color textSecondary) {
    const display = displayFontFamily;
    const body = bodyFontFamily;
    return TextTheme(
      headlineLarge: TextStyle(fontSize: AppFontSize.display, fontWeight: FontWeight.w700, color: textPrimary, height: 1.2, fontFamily: display, fontFamilyFallback: const [body]),
      headlineMedium: TextStyle(fontSize: AppFontSize.headline, fontWeight: FontWeight.w700, color: textPrimary, height: 1.25, fontFamily: display, fontFamilyFallback: const [body]),
      headlineSmall: TextStyle(fontSize: AppFontSize.heading, fontWeight: FontWeight.w600, color: textPrimary, height: 1.3, fontFamily: display, fontFamilyFallback: const [body]),
      titleLarge: TextStyle(fontSize: AppFontSize.title, fontWeight: FontWeight.w600, color: textPrimary, height: 1.3, fontFamily: display, fontFamilyFallback: const [body]),
      titleMedium: TextStyle(fontSize: AppFontSize.xl, fontWeight: FontWeight.w600, color: textPrimary, height: 1.3, fontFamily: display, fontFamilyFallback: const [body]),
      titleSmall: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.w600, color: textPrimary, height: 1.35, fontFamily: display, fontFamilyFallback: const [body]),
      bodyLarge: TextStyle(fontSize: AppFontSize.xl, fontWeight: FontWeight.w400, color: textPrimary, height: 1.45, fontFamily: body),
      bodyMedium: TextStyle(fontSize: AppFontSize.md, fontWeight: FontWeight.w400, color: textPrimary, height: 1.45, fontFamily: body),
      bodySmall: TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w400, color: textSecondary, height: 1.4, fontFamily: body),
      labelLarge: TextStyle(fontSize: AppFontSize.lg, fontWeight: FontWeight.w600, color: textPrimary, fontFamily: body),
      labelMedium: TextStyle(fontSize: AppFontSize.sm, fontWeight: FontWeight.w500, color: textSecondary, fontFamily: body),
      labelSmall: TextStyle(fontSize: AppFontSize.xs, fontWeight: FontWeight.w500, color: textSecondary, letterSpacing: 0.4, fontFamily: body),
    );
  }

  static NavigationBarThemeData _navigation(ColorScheme colorScheme) => NavigationBarThemeData(
        elevation: 0,
        backgroundColor: colorScheme.surface,
        indicatorColor: colorScheme.primaryContainer,
        labelTextStyle: WidgetStateProperty<TextStyle>.fromMap({
          WidgetState.selected: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.sm, fontWeight: FontWeight.w700, color: colorScheme.primary),
          WidgetState.any: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.sm, fontWeight: FontWeight.w500, color: colorScheme.onSurfaceVariant),
        }),
      );

  static ThemeData get darkTheme {
    const colorScheme = ColorScheme.dark(
      primary: primaryPurpleGlow,
      onPrimary: Color(0xFF170F1B),
      primaryContainer: Color(0xFF423040),
      onPrimaryContainer: Color(0xFFF1E2F7),
      secondary: amberGold,
      onSecondary: Colors.black,
      secondaryContainer: Color(0xFF452B00),
      onSecondaryContainer: Color(0xFFFFDDB3),
      tertiary: emeraldBright,
      onTertiary: darkBg,
      tertiaryContainer: Color(0xFF0B3A35),
      onTertiaryContainer: Color(0xFFB8E8DD),
      error: statusDangerDark,
      onError: darkBg,
      errorContainer: Color(0xFF5F141A),
      onErrorContainer: Color(0xFFFEE2E2),
      surface: darkSurface,
      onSurface: darkTextPrimary,
      onSurfaceVariant: darkTextSecondary,
      surfaceContainerHighest: darkSurfaceVariant,
      outline: darkBorder,
      outlineVariant: Color(0xFF483E4F),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      navigationBarTheme: _navigation(colorScheme),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: darkBg,
      canvasColor: darkBg,
      fontFamily: bodyFontFamily,
      textTheme: _buildTextTheme(darkTextPrimary, darkTextSecondary),
      appBarTheme: const AppBarTheme(
        backgroundColor: darkBg,
        foregroundColor: darkTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: darkBorder,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: primaryPurpleGlow,
        unselectedLabelColor: darkTextSecondary,
        indicatorColor: primaryPurpleGlow,
        dividerColor: darkBorder,
        labelStyle: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.lg, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.lg, fontWeight: FontWeight.w500),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: darkSurfaceVariant,
        side: BorderSide(color: darkBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(AppRadius.md))),
        labelStyle: TextStyle(fontFamily: bodyFontFamily, color: darkTextPrimary, fontSize: AppFontSize.sm),
        secondaryLabelStyle: TextStyle(fontFamily: bodyFontFamily, color: darkTextPrimary, fontSize: AppFontSize.sm),
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: darkSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        titleTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: darkTextPrimary, fontSize: AppFontSize.title, fontWeight: FontWeight.w600, height: 1.3),
        contentTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: darkTextPrimary, fontSize: AppFontSize.lg, height: 1.45),
        barrierColor: Colors.black54,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: darkSurfaceVariant,
        contentTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: darkTextPrimary, fontSize: AppFontSize.md),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: deepPurple, borderRadius: BorderRadius.circular(AppRadius.sm)),
        textStyle: const TextStyle(fontFamily: bodyFontFamily, color: Colors.white, fontSize: AppFontSize.sm),
        waitDuration: const Duration(milliseconds: 350),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: darkTextSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primaryPurpleGlow,
        linearTrackColor: darkSurfaceVariant,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: primaryPurpleGlow, width: 1.5),
        ),
        labelStyle: const TextStyle(fontFamily: bodyFontFamily, color: darkTextSecondary),
        hintStyle: const TextStyle(fontFamily: bodyFontFamily, color: darkTextSecondary),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryPurpleGlow,
          foregroundColor: const Color(0xFF170F1B),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryPurpleGlow,
          foregroundColor: const Color(0xFF170F1B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryPurpleGlow,
          side: const BorderSide(color: primaryPurpleGlow),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryPurpleGlow,
        inactiveTrackColor: darkBorder,
        thumbColor: amberGold,
        overlayColor: amberGold.withValues(alpha: 0.2),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
    );
  }

  static ThemeData get lightTheme {
    const colorScheme = ColorScheme.light(
      primary: primaryPurple,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFEDE3E8),
      onPrimaryContainer: Color(0xFF3A1A45),
      secondary: Color(0xFFC89F2D),
      onSecondary: Color(0xFF362700),
      secondaryContainer: Color(0xFFFBF1D6),
      onSecondaryContainer: Color(0xFF523C00),
      tertiary: emeraldGreen,
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFD6F2EA),
      onTertiaryContainer: Color(0xFF0B3A35),
      error: statusDanger,
      onError: Colors.white,
      surface: lightSurface,
      onSurface: lightTextPrimary,
      onSurfaceVariant: lightTextSecondary,
      surfaceContainerHighest: lightSurfaceVariant,
      outline: lightBorder,
      outlineVariant: Color(0xFFD2C7B7),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      navigationBarTheme: _navigation(colorScheme),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      scaffoldBackgroundColor: lightBg,
      canvasColor: lightBg,
      fontFamily: bodyFontFamily,
      textTheme: _buildTextTheme(lightTextPrimary, lightTextSecondary),
      appBarTheme: const AppBarTheme(
        backgroundColor: lightBg,
        foregroundColor: lightTextPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: lightSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: lightBorder,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: primaryPurple,
        unselectedLabelColor: lightTextSecondary,
        indicatorColor: primaryPurple,
        dividerColor: lightBorder,
        labelStyle: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.lg, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(fontFamily: bodyFontFamily, fontSize: AppFontSize.lg, fontWeight: FontWeight.w500),
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: lightSurfaceVariant,
        side: BorderSide(color: lightBorder),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(AppRadius.md))),
        labelStyle: TextStyle(fontFamily: bodyFontFamily, color: lightTextPrimary, fontSize: AppFontSize.sm),
        secondaryLabelStyle: TextStyle(fontFamily: bodyFontFamily, color: lightTextPrimary, fontSize: AppFontSize.sm),
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: lightSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
        titleTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: lightTextPrimary, fontSize: AppFontSize.title, fontWeight: FontWeight.w600, height: 1.3),
        contentTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: lightTextPrimary, fontSize: AppFontSize.lg, height: 1.45),
        barrierColor: Colors.black26,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: deepPurple,
        contentTextStyle: const TextStyle(fontFamily: bodyFontFamily, color: Colors.white, fontSize: AppFontSize.md),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: deepPurple, borderRadius: BorderRadius.circular(AppRadius.sm)),
        textStyle: const TextStyle(fontFamily: bodyFontFamily, color: Colors.white, fontSize: AppFontSize.sm),
        waitDuration: const Duration(milliseconds: 350),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: lightTextSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: primaryPurple,
        linearTrackColor: lightSurfaceVariant,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightSurfaceVariant,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
          borderSide: const BorderSide(color: primaryPurple, width: 1.5),
        ),
        labelStyle: const TextStyle(fontFamily: bodyFontFamily, color: lightTextSecondary),
        hintStyle: const TextStyle(fontFamily: bodyFontFamily, color: lightTextSecondary),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryPurple,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryPurple,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primaryPurple,
          side: const BorderSide(color: primaryPurple),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
          textStyle: const TextStyle(fontFamily: bodyFontFamily, fontWeight: FontWeight.w600, fontSize: AppFontSize.xl),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryPurple,
        inactiveTrackColor: lightBorder,
        thumbColor: primaryPurple,
        overlayColor: primaryPurple.withValues(alpha: 0.2),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
    );
  }
}

class AppFontSize {
  static const double xs = 11;
  static const double sm = 12;
  static const double md = 13;
  static const double lg = 14;
  static const double xl = 15;
  static const double title = 17;
  static const double heading = 19;
  static const double headline = 22;
  static const double display = 26;
}
