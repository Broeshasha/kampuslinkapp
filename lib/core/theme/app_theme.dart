import 'package:flutter/material.dart';

import 'palette.dart';
import 'tokens.dart';
import '../../ui/fhemt/motion.dart' show fhemtPageTransitions;

/// Brand reference (the dark identity), from FPalette (palette.dart). Screens do NOT use these directly:
/// they read `context.kc` so light and dark both work (D-011).
abstract final class AppColors {
  static const background = FPalette.dBg;
  static const surface = FPalette.dSurface;
  static const border = FPalette.dHairline;
  static const accent = FPalette.dBrand;
  static const textPrimary = FPalette.dText;
  static const textSecondary = FPalette.dTextSoft;
  static const official = FPalette.dSuccess;
  static const verified = FPalette.dBrand;
  static const community = FPalette.dCommunity;
  static const danger = FPalette.dDanger;
}

/// Semantic colours for one brightness. Read with `context.kc`.
@immutable
class KampusColors extends ThemeExtension<KampusColors> {
  const KampusColors({
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.accent,
    required this.onAccent,
    required this.accentText,
    required this.accentAlt,
    required this.textPrimary,
    required this.textSecondary,
    required this.official,
    required this.community,
    required this.danger,
    required this.success,
    required this.warning,
    required this.xp,
    required this.streak,
  });

  final Color background, surface, surfaceRaised, border;
  final Color accent, onAccent, accentText, accentAlt;
  final Color textPrimary, textSecondary;
  final Color official, community, danger, success, warning, xp, streak;

  static const dark = KampusColors(
    background: FPalette.dBg,
    surface: FPalette.dSurface,
    surfaceRaised: FPalette.dRaised,
    border: FPalette.dHairline,
    accent: FPalette.dBrand,
    onAccent: FPalette.ink,
    accentText: FPalette.dBrandText,
    accentAlt: FPalette.dAccentAlt,
    textPrimary: FPalette.dText,
    textSecondary: FPalette.dTextSoft,
    official: FPalette.dSuccess,
    community: FPalette.dCommunity,
    danger: FPalette.dDanger,
    success: FPalette.dSuccess,
    warning: FPalette.dWarning,
    xp: FPalette.dXp,
    streak: FPalette.spark,
  );

  static const light = KampusColors(
    background: FPalette.lBg,
    surface: FPalette.lSurface,
    surfaceRaised: FPalette.lRaised,
    border: FPalette.lHairline,
    accent: FPalette.lBrand,
    onAccent: FPalette.white,
    accentText: FPalette.lBrandText,
    accentAlt: FPalette.lAccentAlt,
    textPrimary: FPalette.lText,
    textSecondary: FPalette.lTextSoft,
    official: FPalette.lSuccess,
    community: FPalette.lCommunity,
    danger: FPalette.lDanger,
    success: FPalette.lSuccess,
    warning: FPalette.lWarning,
    xp: FPalette.lXp,
    streak: FPalette.lFlame,
  );

  /// Accent to violet neighbour: primary buttons, streak, highlights.
  LinearGradient get accentGradient => LinearGradient(
    colors: [accent, accentAlt],
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
  );

  @override
  KampusColors copyWith() => this;

  /// The same palette with another text colour (an equipped card skin).
  KampusColors withText(Color fg) => KampusColors(
    background: background,
    surface: surface,
    surfaceRaised: surfaceRaised,
    border: border,
    accent: accent,
    onAccent: onAccent,
    accentText: accentText,
    accentAlt: accentAlt,
    textPrimary: fg,
    textSecondary: fg.withValues(alpha: 0.75),
    official: official,
    community: community,
    danger: danger,
    success: success,
    warning: warning,
    xp: xp,
    streak: streak,
  );

  /// The same palette with another accent (an equipped Shop theme).
  KampusColors withAccent(Color a, {required bool dark}) => KampusColors(
    background: background,
    surface: surface,
    surfaceRaised: surfaceRaised,
    border: border,
    accent: a,
    onAccent: onAccent,
    accentText: dark ? (Color.lerp(a, FPalette.white, 0.25) ?? a) : a,
    accentAlt: accentAlt,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    official: official,
    community: community,
    danger: danger,
    success: success,
    warning: warning,
    xp: xp,
    streak: streak,
  );

  @override
  KampusColors lerp(ThemeExtension<KampusColors>? other, double t) {
    if (other is! KampusColors) return this;
    return t < 0.5 ? this : other;
  }
}

extension KampusThemeX on BuildContext {
  KampusColors get kc =>
      Theme.of(this).extension<KampusColors>() ?? KampusColors.dark;
}

abstract final class AppTheme {
  static ThemeData get dark => _build(KampusColors.dark, Brightness.dark);
  static ThemeData get light => _build(KampusColors.light, Brightness.light);

  /// [accent] = the accent of the equipped Shop theme (null = normal look).
  static ThemeData lightWith(Color? accent) => accent == null
      ? light
      : _build(
          KampusColors.light.withAccent(accent, dark: false),
          Brightness.light,
        );

  static ThemeData darkWith(Color? accent) => accent == null
      ? dark
      : _build(
          KampusColors.dark.withAccent(accent, dark: true),
          Brightness.dark,
        );

  static ThemeData _build(KampusColors c, Brightness brightness) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: c.accent,
          brightness: brightness,
        ).copyWith(
          primary: c.accent,
          onPrimary: c.onAccent,
          secondary: c.accentAlt,
          surface: c.surface,
          onSurface: c.textPrimary,
          onSurfaceVariant: c.textSecondary,
          outline: c.border,
          outlineVariant: c.border,
          error: c.danger,
        );
    final indicator = c.accent.withValues(alpha: 0.18);
    return ThemeData(
      useMaterial3: true,
      // polish 10: one page transition (fade + 8 % slide; lite = fade)
      pageTransitionsTheme: fhemtPageTransitions,
      fontFamily: KFonts.family,
      fontFamilyFallback: KFonts.fallback,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.background,
      dividerColor: c.border,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.background,
        foregroundColor: c.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        // pushed pages (settings, a module, the NB lobby...): one title
        // size and weight everywhere (UI review 6 Dec); tab roots use 22
        titleTextStyle: TextStyle(
          fontFamily: KFonts.family,
          fontFamilyFallback: KFonts.fallback,
          fontSize: 20,
          height: 28 / 20,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.card),
          side: BorderSide(color: c.border),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surface,
        selectedColor: indicator,
        side: BorderSide(color: c.border),
        labelStyle: TextStyle(
          fontFamily: KFonts.family,
          fontFamilyFallback: KFonts.fallback,
          color: c.textPrimary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.chip),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        indicatorColor: indicator,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? c.accentText
                : c.textSecondary,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: KFonts.family,
            fontFamilyFallback: KFonts.fallback,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w400,
            color: states.contains(WidgetState.selected)
                ? c.accentText
                : c.textSecondary,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.background,
        indicatorColor: indicator,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: c.accentText),
        unselectedIconTheme: IconThemeData(color: c.textSecondary),
        selectedLabelTextStyle: TextStyle(
          fontFamily: KFonts.family,
          fontFamilyFallback: KFonts.fallback,
          color: c.accentText,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: KFonts.family,
          fontFamilyFallback: KFonts.fallback,
          color: c.textSecondary,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: c.accent,
          foregroundColor: c.onAccent,
          minimumSize: const Size(48, 52),
          textStyle: const TextStyle(
            fontFamily: KFonts.family,
            fontFamilyFallback: KFonts.fallback,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KRadius.button),
          ),
        ),
      ),
    );
  }
}
