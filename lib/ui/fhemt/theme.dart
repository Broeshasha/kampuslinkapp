import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import 'tokens.dart';

/// ThemeData for the Phase 2 look (behind app_config p2_new_look). Keeps
/// KampusColors in the theme so every old screen still works.
abstract final class FhemtTheme {
  /// Cairo + Noto fallbacks; 'NotoColorEmoji' is only a name: on phones it
  /// is not bundled and the system emoji font is used (tests load one).
  static const fallback = [...KFonts.fallback, 'NotoColorEmoji'];

  /// FType styles carry no font family; button styles REPLACE the inherited
  /// style, so they must name Cairo themselves.
  static TextStyle _font(TextStyle s) =>
      s.copyWith(fontFamily: KFonts.family, fontFamilyFallback: fallback);

  static ThemeData dark() => _build(FhemtColors.dark, KampusColors.dark);
  static ThemeData light() => _build(FhemtColors.light, KampusColors.light);

  static ThemeData _build(FhemtColors f, KampusColors k) {
    final base = f.isDark ? AppTheme.dark : AppTheme.light;
    // Old screens read KampusColors: align their surfaces with the new look.
    final kc = KampusColors(
      background: f.bg,
      surface: f.surface,
      surfaceRaised: f.surfaceRaised,
      border: f.hairline,
      accent: f.brand,
      onAccent: FhemtColors.onColor(f.brand),
      accentText: f.brandText,
      accentAlt: k.accentAlt,
      textPrimary: f.text,
      textSecondary: f.textSoft,
      official: k.official,
      community: k.community,
      danger: f.danger,
      success: f.success,
      warning: f.warning,
      xp: f.xp,
      streak: f.flame,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: KFonts.family,
        fontFamilyFallback: fallback,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: KFonts.family,
        fontFamilyFallback: fallback,
      ),
      scaffoldBackgroundColor: f.bg,
      canvasColor: f.bg,
      extensions: [kc, f],
      colorScheme: base.colorScheme.copyWith(
        primary: f.brand,
        onPrimary: FhemtColors.onColor(f.brand),
        surface: f.surface,
        onSurface: f.text,
        onSurfaceVariant: f.textSoft,
        outline: f.hairline,
        outlineVariant: f.hairline,
        error: f.danger,
        surfaceContainerHighest: f.surfaceRaised,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: f.bg,
        foregroundColor: f.text,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: f.surface,
        // Fewer borders: tone only.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.card),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: FhemtColors.mainFill(f.brand),
          foregroundColor: FhemtColors.onMain,
          minimumSize: const Size(48, 48),
          textStyle: _font(FType.bodyStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KRadius.button),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: f.text,
          minimumSize: const Size(48, 40),
          side: BorderSide(color: f.hairline, width: 1.2),
          textStyle: _font(FType.label),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KRadius.button),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: f.brandText,
          minimumSize: const Size(48, 40),
          textStyle: _font(FType.label),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        labelStyle: _font(FType.label).copyWith(color: f.text),
        backgroundColor: f.surfaceSunken,
        side: BorderSide.none,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: f.surfaceRaised,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(KRadius.sheet),
          ),
        ),
      ),
      dividerColor: f.hairline,
    );
  }
}
