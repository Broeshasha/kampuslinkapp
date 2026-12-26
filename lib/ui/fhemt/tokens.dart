import 'package:flutter/material.dart';

import '../../core/theme/palette.dart';
import '../../core/theme/tokens.dart';

export '../../core/theme/palette.dart';

/// Fhemt colour tokens (docs/claude/COLOURS.md; values: FPalette in
/// lib/core/theme/palette.dart, the only place with colour codes).
/// Read with `context.fc`. KampusColors (old screens) uses the same values.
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
    required this.wrong,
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

  /// Wrong answer / low time: soft muted coral (with a shake), never the
  /// alarm red [danger], which is kept for real errors.
  final Color wrong;

  /// The one amber spark (Play tab, streak flame): a fill / icon colour.
  Color get spark => FPalette.spark;

  /// Text and icons ON [spark].
  Color get onSpark => FPalette.onSpark;

  bool get isDark => brightness == Brightness.dark;

  static const dark = FhemtColors(
    brightness: Brightness.dark,
    bg: FPalette.dBg,
    surface: FPalette.dSurface,
    surfaceRaised: FPalette.dRaised,
    surfaceSunken: FPalette.dSunken,
    hairline: FPalette.dHairline,
    text: FPalette.dText,
    textSoft: FPalette.dTextSoft,
    textFaint: FPalette.dTextFaint,
    brand: FPalette.dBrand,
    brandText: FPalette.dBrandText,
    success: FPalette.dSuccess,
    wrong: FPalette.dWrong,
    danger: FPalette.dDanger,
    warning: FPalette.dWarning,
    live: FPalette.dWrong,
    night: FPalette.dNight,
    xp: FPalette.dXp,
    ice: FPalette.dIce,
    flame: FPalette.spark,
    bot: FPalette.dBot,
  );

  static const light = FhemtColors(
    brightness: Brightness.light,
    bg: FPalette.lBg,
    surface: FPalette.lSurface,
    surfaceRaised: FPalette.lRaised,
    surfaceSunken: FPalette.lSunken,
    hairline: FPalette.lHairline,
    text: FPalette.lText,
    textSoft: FPalette.lTextSoft,
    textFaint: FPalette.lTextFaint,
    brand: FPalette.lBrand,
    brandText: FPalette.lBrandText,
    success: FPalette.lSuccess,
    wrong: FPalette.lWrong,
    danger: FPalette.lDanger,
    warning: FPalette.lWarning,
    live: FPalette.lWrong,
    night: FPalette.lNight,
    xp: FPalette.lXp,
    ice: FPalette.lIce,
    flame: FPalette.lFlame,
    bot: FPalette.lBot,
  );

  /// White or near-black, whichever reads better on [background].
  static Color onColor(Color background) {
    final l = background.computeLuminance();
    const dark = FPalette.ink;
    final dl = dark.computeLuminance();
    final onWhite = 1.05 / (l + 0.05);
    final onDark = (l + 0.05) / (dl + 0.05);
    return onWhite >= onDark ? FPalette.white : dark;
  }

  /// Label colour of every main (filled) button: white (one style app-wide,
  /// 6 Dec). Put it on [mainFill], never on a raw accent.
  static const onMain = FPalette.white;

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
  Color onSubject(FSubject s) => isDark ? FPalette.ink : FPalette.white;

  /// Soft subject fill (chips, header cards); [subject] reads on it.
  Color subjectTint(FSubject s) => tint(subject(s), 0.12);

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

  /// [accent] mixed over the surface: soft fills for chips and card tints
  /// (calm: 5-12 % of the colour, colour pass 9 Dec).
  Color tint(Color accent, [double amount = 0.12]) =>
      Color.alphaBlend(accent.withValues(alpha: amount), surface);

  /// The accent made readable as text on this theme's surfaces.
  Color readable(Color accent) => isDark
      ? (Color.lerp(accent, FPalette.white, 0.18) ?? accent)
      : (Color.lerp(accent, FPalette.shade, 0.45) ?? accent);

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
        wrong: wrong,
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
  maths(FPalette.mathsL, FPalette.mathsD, Icons.functions_rounded),
  physics(FPalette.physicsL, FPalette.physicsD, Icons.bolt_rounded),
  chemistry(FPalette.chemistryL, FPalette.chemistryD, Icons.science_rounded),
  svt(FPalette.svtL, FPalette.svtD, Icons.eco_rounded),
  arabic(FPalette.arabicL, FPalette.arabicD, Icons.menu_book_rounded),
  french(FPalette.frenchL, FPalette.frenchD, Icons.translate_rounded),
  english(FPalette.englishL, FPalette.englishD, Icons.language_rounded),
  philosophy(
    FPalette.philosophyL,
    FPalette.philosophyD,
    Icons.psychology_rounded,
  ),
  historyGeo(FPalette.historyGeoL, FPalette.historyGeoD, Icons.public_rounded),
  islamic(FPalette.islamicL, FPalette.islamicD, Icons.auto_stories_rounded),
  tamazight(
    FPalette.tamazightL,
    FPalette.tamazightD,
    Icons.text_fields_rounded,
  ),
  general(FPalette.generalL, FPalette.generalD, Icons.school_rounded);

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
  3004 || 3014 || 3015 || 3023 || 3027 => FSubject.maths, // SE, M, TM, GE, LP
  // 3029-3031: the extra chapters of LP, subjects of their own
  3005 || 3029 => FSubject.historyGeo,
  3006 || 3020 || 3026 => FSubject.philosophy, // SE, TM + GE, LP
  3007 || 3030 => FSubject.english,
  // language subjects (SQL 109): their own colour + icon, not «general»
  3008 || 3025 => FSubject.arabic,
  3009 || 3031 => FSubject.french,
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
  return v == null ? null : Color(FPalette.shade.toARGB32() | v);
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
      color: FPalette.shade.withValues(alpha: c.isDark ? 0.30 : 0.08),
      blurRadius: 24,
      offset: const Offset(0, 8),
    ),
  ];

  static List<BoxShadow> glow(Color accent) => [
    BoxShadow(
      color: accent.withValues(alpha: 0.20),
      blurRadius: 20,
      offset: const Offset(0, 4),
    ),
  ];
}

/// Motion (DESIGN_SPEC 3). Use [FhemtLook.of(context).d] to respect
/// reduce motion.
/// polish 10: the same values as [KMotion] (one motion style).
abstract final class FMotion {
  static const fast = KMotion.fast;
  static const normal = KMotion.normal;
  static const navHide = KMotion.pageOut;
  static const slow = Duration(milliseconds: 350);
  static const celebrate = Duration(milliseconds: 1400);
  static const pulse = Duration(milliseconds: 1600);
  static const curveIn = KMotion.curveIn;
  static const curveOut = KMotion.curveOut;
}

/// Numbers always with Western digits (never an `ar` NumberFormat).
String fNum(num n) => n is int ? '$n' : n.toStringAsFixed(0);

/// 24 h "HH:mm", Western digits.
String fTime(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
