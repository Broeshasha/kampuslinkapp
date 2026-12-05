import 'package:flutter/material.dart';

import 'tokens.dart';

/// Brand reference (the dark identity). Screens do NOT use these directly:
/// they read `context.kc` so light and dark both work (D-011).
abstract final class AppColors {
  static const background = Color(0xFF0E0F11);
  static const surface = Color(0xFF17181B);
  static const border = Color(0xFF24262A);
  static const accent = Color(0xFF3E7BFA);
  static const textPrimary = Color(0xFFF2F3F5);
  static const textSecondary = Color(0xFFA6A9B0);
  static const official = Color(0xFF2FA86B);
  static const verified = Color(0xFF3E7BFA);
  static const community = Color(0xFFE0A937);
  static const danger = Color(0xFFD9534F);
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
    background: Color(0xFF0E0F11),
    surface: Color(0xFF17181B),
    surfaceRaised: Color(0xFF1F2024),
    border: Color(0xFF24262A),
    accent: Color(0xFF3E7BFA),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF6A98FB),
    accentAlt: Color(0xFF7C8CF8),
    textPrimary: Color(0xFFF2F3F5),
    textSecondary: Color(0xFFA6A9B0),
    official: Color(0xFF2FA86B),
    community: Color(0xFFE0A937),
    danger: Color(0xFFD9534F),
    success: Color(0xFF2FA86B),
    warning: Color(0xFFF28C38),
    xp: Color(0xFFE0A937),
    streak: Color(0xFFF28C38),
  );

  static const light = KampusColors(
    background: Color(0xFFF5F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    border: Color(0xFFE2E4E8),
    accent: Color(0xFF2357D9),
    onAccent: Color(0xFFFFFFFF),
    accentText: Color(0xFF2357D9),
    accentAlt: Color(0xFF5B5BD6),
    textPrimary: Color(0xFF121317),
    textSecondary: Color(0xFF5A5F69),
    official: Color(0xFF1E7D4E),
    community: Color(0xFF8F6508),
    danger: Color(0xFFB83431),
    success: Color(0xFF1E7D4E),
    warning: Color(0xFFB4561A),
    xp: Color(0xFF8F6508),
    streak: Color(0xFFB4561A),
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
    accentText: dark ? (Color.lerp(a, const Color(0xFFFFFFFF), 0.25) ?? a) : a,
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
