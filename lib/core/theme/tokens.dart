import 'package:flutter/animation.dart';

import 'palette.dart';

/// Spacing scale (dp). Use these, never raw numbers, in screens.
abstract final class KSpace {
  static const double xs = 4, sm = 8, md = 12, lg = 16, xl = 24, xxl = 32;
}

/// Corner radii (dp).
abstract final class KRadius {
  static const double chip = 12, button = 16, card = 20, sheet = 28;
}

/// Motion: ONE style for the whole app (polish 10). Fade + 8 % slide,
/// 280 ms in / 220 ms out, easeOutCubic in / easeInCubic out; sheets 250 ms,
/// dialogs 150 ms; the first 4 list items 45 ms apart. Lite = fades only;
/// reduce motion = none. FMotion (ui/fhemt) uses these same values.
abstract final class KMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 250);
  static const slow = Duration(milliseconds: 300);
  static const curve = Curves.easeOutCubic;

  /// Pages.
  static const pageIn = Duration(milliseconds: 280);
  static const pageOut = Duration(milliseconds: 220);
  static const curveIn = Curves.easeOutCubic;
  static const curveOut = Curves.easeInCubic;

  /// The slide part of a page / item entrance (8 % of its size).
  static const slide = 0.08;

  /// Sheets and dialogs.
  static const sheet = Duration(milliseconds: 250);
  static const dialog = Duration(milliseconds: 150);

  /// List entrance: the first [staggerCount] items, [stagger] apart.
  static const stagger = Duration(milliseconds: 45);
  static const staggerCount = 4;
}

/// Layout breakpoints (dp of available width).
/// compact < medium <= medium-layout < expanded <= expanded-layout.
/// Max widths of the responsive helpers (lib/ui/responsive.dart).
abstract final class KBreakpoints {
  static const double medium = 600, expanded = 840;

  /// Lesson / reading text: ~70 characters a line.
  static const double readingMaxWidth = 680;

  /// Forms, onboarding, settings, cards, quiz.
  static const double formMaxWidth = 600;

  /// Pages with shelves and grids (more items, not bigger ones).
  static const double wideMaxWidth = 1040;

  /// Main buttons on wide screens.
  static const double buttonMaxWidth = 400;

  /// The phone-shaped centre of Reels / cards / games on wide screens.
  static const double phoneFrameWidth = 480;

  /// Bottom sheets shown as centred dialogs on wide screens.
  static const double sheetMaxWidth = 560;
}

/// 12 module accents (MASTER_PLAN 9). A module's colour = id mod 12.
const moduleAccents = FPalette.moduleAccents;

Color moduleAccent(int moduleId) =>
    moduleAccents[moduleId.abs() % moduleAccents.length];

/// Bundled fonts (offline). Cairo for Arabic + Latin; Noto fills the gaps
/// (Greek, modifier letters like U+1D35, arrows like U+27F6, symbols).
abstract final class KFonts {
  static const family = 'Cairo';
  static const fallback = ['NotoSans', 'NotoSansMath', 'NotoSansSymbols'];
}
