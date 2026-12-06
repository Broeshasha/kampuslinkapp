import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';

/// Fhemt Phase 2 colour tokens (docs/claude/DESIGN_SPEC.md section 1).
/// Read with `context.fc`. Lives next to the old KampusColors in the theme.
@immutable
class FhemtColors extends ThemeExtension<FhemtColors> {
  const FhemtColors({
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceSunken,
    required this.hairline,
    required this.text,
    required this.textSoft,
    required this.textFaint,
    required this.brand,
    required this.brandText,
    required this.success,
    required this.danger,
    required this.warning,
    required this.live,
    required this.night,
    required this.xp,
    required this.ice,
    required this.flame,
    required this.bot,
  });

  final Brightness brightness;
  final Color bg, surface, surfaceRaised, surfaceSunken, hairline;
  final Color text, textSoft, textFaint, brand, brandText;
  final Color success, danger, warning, live, night, xp, ice, flame, bot;

  bool get isDark => brightness == Brightness.dark;

  static const dark = FhemtColors(
    brightness: Brightness.dark,
    bg: Color(0xFF0B0D12),
    surface: Color(0xFF141720),
    surfaceRaised: Color(0xFF1C202B),
    surfaceSunken: Color(0xFF0F1118),
    hairline: Color(0xFF252A36),
    text: Color(0xFFF3F4F7),
    textSoft: Color(0xFFA9AEBB),
    textFaint: Color(0xFF737A8A),
    brand: Color(0xFF4D7CFF),
    brandText: Color(0xFF7FA2FF),
    success: Color(0xFF34C27A),
    danger: Color(0xFFFF5C5C),
    warning: Color(0xFFFFB020),
    live: Color(0xFFFF3B4E),
    night: Color(0xFF8B5CF6),
    xp: Color(0xFFF5B83D),
    ice: Color(0xFF7DD3FC),
    flame: Color(0xFFFF8A2B),
    bot: Color(0xFF9AA3B5),
  );

  static const light = FhemtColors(
    brightness: Brightness.light,
    bg: Color(0xFFF4F5F8),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceSunken: Color(0xFFECEEF2),
    hairline: Color(0xFFE1E4EA),
    text: Color(0xFF11131A),
    textSoft: Color(0xFF545A66),
    textFaint: Color(0xFF8A909C),
    brand: Color(0xFF2F5FE0),
    brandText: Color(0xFF2F5FE0),
    success: Color(0xFF1E8A55),
    danger: Color(0xFFC93636),
    warning: Color(0xFFB26B00),
    live: Color(0xFFD91E33),
    night: Color(0xFF6D3FE0),
    xp: Color(0xFF9A6A00),
    ice: Color(0xFF0E7FB0),
    flame: Color(0xFFD2600A),
    bot: Color(0xFF5E6676),
  );

  /// White or near-black, whichever reads better on [background].
  static Color onColor(Color background) {
    final l = background.computeLuminance();
    const dark = Color(0xFF0B0D12);
    final dl = dark.computeLuminance();
    final onWhite = 1.05 / (l + 0.05);
    final onDark = (l + 0.05) / (dl + 0.05);
    return onWhite >= onDark ? const Color(0xFFFFFFFF) : dark;
  }

  /// Label colour of every main (filled) button: white (one style app-wide,
  /// 6 Dec). Put it on [mainFill], never on a raw accent.
  static const onMain = Color(0xFFFFFFFF);

  /// Fill of a main button in [c]'s colour: [c] made darker until white
  /// text on it reads >= 4.5:1 (AA). Colours already dark enough are kept.
  static Color mainFill(Color c) {
    var hsl = HSLColor.fromColor(c.withValues(alpha: 1));
    for (var i = 0; i < 60; i++) {
      final col = hsl.toColor();
      if (contrastRatio(onMain, col) >= 4.5) return col;
      hsl = hsl.withLightness((hsl.lightness - 0.02).clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }

  /// The one main-button style: [mainFill] of [c] with white text.
  static ButtonStyle mainButton(Color c, {Size? minimumSize}) =>
      FilledButton.styleFrom(
        backgroundColor: mainFill(c),
        foregroundColor: onMain,
        minimumSize: minimumSize,
      );

  /// The subject's colour for this theme: fills, headers, icons AND text
  /// (AA on surface, page and its own [subjectTint]).
  Color subject(FSubject s) => isDark ? s.dark : s.light;

  /// Text and icons drawn ON [subject] (white in light, near-black in dark).
  Color onSubject(FSubject s) =>
      isDark ? const Color(0xFF0B0D12) : const Color(0xFFFFFFFF);

  /// Soft subject fill (chips, header cards); [subject] reads on it.
  Color subjectTint(FSubject s) => tint(subject(s), 0.16);

  /// A module's colour: its subject's for bac modules, today's accent for
  /// university modules (unchanged).
  Color module(int moduleId) {
    final s = subjectForModule(moduleId);
    return s == FSubject.general ? moduleAccent(moduleId) : subject(s);
  }

  /// A chapter (world) accent for this theme: [chapterAccent] turned from
  /// the theme's subject tone, then made readable ([accessible]).
  Color chapter(FSubject s, int chapterIndex, {String? cdnAccent}) {
    final parsed = parseHexColor(cdnAccent);
    if (parsed != null) return accessible(parsed);
    final hsl = HSLColor.fromColor(subject(s));
    final turn = ((chapterIndex % 5) - 2) * 9.0;
    return accessible(hsl.withHue((hsl.hue + turn) % 360).toColor());
  }

  /// [c] made lighter (dark theme) or darker (light theme) until it reads
  /// as text on [surface] and [bg] at >= [ratio]:1. For CDN and chapter
  /// accents whose contrast is not known in advance.
  Color accessible(Color c, [double ratio = 4.5]) {
    var hsl = HSLColor.fromColor(c.withValues(alpha: 1));
    for (var i = 0; i < 50; i++) {
      final col = hsl.toColor();
      if (contrastRatio(col, surface) >= ratio &&
          contrastRatio(col, bg) >= ratio) {
        return col;
      }
      final l = isDark ? hsl.lightness + 0.02 : hsl.lightness - 0.02;
      hsl = hsl.withLightness(l.clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }

  /// [accent] mixed over the surface: soft fills for chips and card tints.
  Color tint(Color accent, [double amount = 0.16]) =>
      Color.alphaBlend(accent.withValues(alpha: amount), surface);

  /// The accent made readable as text on this theme's surfaces.
  Color readable(Color accent) => isDark
      ? (Color.lerp(accent, const Color(0xFFFFFFFF), 0.18) ?? accent)
      : (Color.lerp(accent, const Color(0xFF000000), 0.45) ?? accent);

  @override
  FhemtColors copyWith({Color? brand, Color? night, Color? live}) =>
      FhemtColors(
        brightness: brightness,
        bg: bg,
        surface: surface,
        surfaceRaised: surfaceRaised,
        surfaceSunken: surfaceSunken,
        hairline: hairline,
        text: text,
        textSoft: textSoft,
        textFaint: textFaint,
        brand: brand ?? this.brand,
        brandText: brand == null ? brandText : readable(brand),
        success: success,
        danger: danger,
        warning: warning,
        live: live ?? this.live,
        night: night ?? this.night,
        xp: xp,
        ice: ice,
        flame: flame,
        bot: bot,
      );

  @override
  FhemtColors lerp(ThemeExtension<FhemtColors>? other, double t) {
    if (other is! FhemtColors) return this;
    return t < 0.5 ? this : other;
  }
}

/// WCAG 2 contrast ratio of two opaque colours (1..21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

extension FhemtThemeX on BuildContext {
  FhemtColors get fc =>
      Theme.of(this).extension<FhemtColors>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? FhemtColors.dark
          : FhemtColors.light);
}

/// One colour per subject, the same in every stream (DESIGN_SPEC 1.3).
/// Two tones per subject, both checked by test/fhemt/subject_palette_test:
/// [light] = light theme (white text on it >= 4.5:1; it also reads as text
/// on white, on the page and on its own 16 % tint); [dark] = dark theme
/// (near-black text on it; it reads as text on the dark surfaces).
/// Read it with `context.fc.subject(s)`. Flat colours: fine in lite mode.
enum FSubject {
  maths(Color(0xFFAC4400), Color(0xFFFF8A3D), Icons.functions_rounded),
  physics(Color(0xFF0054F2), Color(0xFF5590FF), Icons.bolt_rounded),
  chemistry(Color(0xFF7A22FF), Color(0xFFAD76FF), Icons.science_rounded),
  svt(Color(0xFF1B744A), Color(0xFF2BB673), Icons.eco_rounded),
  arabic(Color(0xFF816115), Color(0xFFE0B040), Icons.menu_book_rounded),
  french(Color(0xFF1C6F7B), Color(0xFF3EC1D3), Icons.translate_rounded),
  english(Color(0xFFC0124D), Color(0xFFF06292), Icons.language_rounded),
  philosophy(Color(0xFF4A4FB8), Color(0xFF9AA0FF), Icons.psychology_rounded),
  historyGeo(Color(0xFF8F592F), Color(0xFFC98B5A), Icons.public_rounded),
  islamic(Color(0xFF277067), Color(0xFF3FB8A8), Icons.auto_stories_rounded),
  tamazight(Color(0xFFB13E1A), Color(0xFFE5734F), Icons.text_fields_rounded),
  general(Color(0xFF2550D0), Color(0xFF658EFF), Icons.school_rounded);

  const FSubject(this.light, this.dark, this.icon);

  final Color light, dark;
  final IconData icon;

  /// The bright (dark-theme) tone, theme-free: decoration and old call
  /// sites. For text, headers and fills use `context.fc.subject(s)`.
  Color get color => dark;

  /// From a CDN / home.json name ("physics", "svt"...); unknown -> general.
  static FSubject parse(Object? name) {
    for (final s in values) {
      if (s.name == name) return s;
    }
    return general;
  }
}

/// Bac modules known today. The CDN may send `subject` and override this.
FSubject subjectForModule(int moduleId) => switch (moduleId) {
  3001 || 3011 => FSubject.svt,
  3002 || 3012 => FSubject.physics,
  3003 || 3013 => FSubject.chemistry,
  3004 || 3014 => FSubject.maths,
  3005 => FSubject.historyGeo,
  3006 => FSubject.philosophy,
  3007 => FSubject.english,
  // language subjects (SQL 109): their own colour + icon, not «general»
  3008 => FSubject.arabic,
  3009 => FSubject.french,
  _ => FSubject.general,
};

/// Colour of a module: subject colour for bac, today's accents for
/// university modules (unchanged).
Color moduleColor(int moduleId) {
  final s = subjectForModule(moduleId);
  return s == FSubject.general ? moduleAccent(moduleId) : s.color;
}

/// A chapter's accent: the CDN `accent` when given, else derived from the
/// subject colour (hue turned by (index % 5 - 2) x 9 degrees). Stable.
Color chapterAccent(FSubject subject, int chapterIndex, {String? cdnAccent}) {
  final parsed = parseHexColor(cdnAccent);
  if (parsed != null) return parsed;
  final hsl = HSLColor.fromColor(subject.color);
  final turn = ((chapterIndex % 5) - 2) * 9.0;
  return hsl.withHue((hsl.hue + turn) % 360).toColor();
}

/// "#RRGGBB" -> Color; anything else -> null.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final h = hex.trim().replaceFirst('#', '');
  if (h.length != 6) return null;
  final v = int.tryParse(h, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// Type scale (DESIGN_SPEC 2). Line heights are generous for Arabic.
abstract final class FType {
  static const display = TextStyle(
    fontSize: 28,
    height: 40 / 28,
    fontWeight: FontWeight.w700,
  );
  static const title = TextStyle(
    fontSize: 22,
    height: 32 / 22,
    fontWeight: FontWeight.w700,
  );
  static const headline = TextStyle(
    fontSize: 18,
    height: 28 / 18,
    fontWeight: FontWeight.w700,
  );
  static const body = TextStyle(
    fontSize: 16,
    height: 26 / 16,
    fontWeight: FontWeight.w400,
  );
  static const bodyStrong = TextStyle(
    fontSize: 16,
    height: 26 / 16,
    fontWeight: FontWeight.w600,
  );
  static const small = TextStyle(
    fontSize: 14,
    height: 22 / 14,
    fontWeight: FontWeight.w400,
  );
  static const label = TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w600,
  );
  static const caption = TextStyle(
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w400,
  );

  /// Counters: tabular figures so numbers do not jump.
  static TextStyle number(double size, {Color? color}) => TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w700,
    height: 1.1,
    color: color,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Cairo + fallbacks on a style. Needed where a widget REPLACES the
/// inherited text style (chips, button styles) instead of merging it.
TextStyle fFont(TextStyle s) => s.copyWith(
  fontFamily: KFonts.family,
  fontFamilyFallback: const [...KFonts.fallback, 'NotoColorEmoji'],
);

/// Radii beyond KRadius.
abstract final class FRadius {
  static const double pill = 999;
}

/// Elevation (DESIGN_SPEC 3).
abstract final class FElev {
  static List<BoxShadow> float(FhemtColors c) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: c.isDark ? 0.35 : 0.12),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];

  static List<BoxShadow> glow(Color accent) => [
    BoxShadow(
      color: accent.withValues(alpha: 0.30),
      blurRadius: 20,
      offset: const Offset(0, 4),
    ),
  ];
}

/// Motion (DESIGN_SPEC 3). Use [FhemtLook.of(context).d] to respect
/// reduce motion.
abstract final class FMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
  static const navHide = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 350);
  static const celebrate = Duration(milliseconds: 1400);
  static const pulse = Duration(milliseconds: 1600);
  static const curveIn = Curves.easeOutCubic;
  static const curveOut = Curves.easeInCubic;
}

/// Numbers always with Western digits (never an `ar` NumberFormat).
String fNum(num n) => n is int ? '$n' : n.toStringAsFixed(0);

/// 24 h "HH:mm", Western digits.
String fTime(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
