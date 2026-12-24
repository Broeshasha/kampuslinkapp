import 'package:flutter/painting.dart';

/// THE ONLY PLACE WITH COLOUR CODES (colour pass, founder 9 Dec).
///
/// Every colour of the app comes from here, through the tokens:
/// `context.fc` (FhemtColors, lib/ui/fhemt/tokens.dart) and `context.kc`
/// (KampusColors, lib/core/theme/app_theme.dart), both built from these
/// values so light and dark come from one set. Widgets never write a
/// `Color(0x...)` or `Colors.x` (test/fhemt/no_hard_coded_colours_test.dart).
///
/// The look ("big app", calm): neutrals tinted a few percent toward the
/// brand blue, dark mode = dark grey (never pure black), strong colour only
/// where the eye should go (main button, current tab, progress, the one
/// amber spark). Contrast ratios: docs/claude/COLOURS.md.
abstract final class FPalette {
  // ---------------------------------------------------------- neutrals
  // Light: soft cool greys (about 3 % brand blue in them).
  static const lBg = Color(0xFFF5F6F9);
  static const lSurface = Color(0xFFFDFDFE);
  static const lRaised = Color(0xFFFFFFFF);
  static const lSunken = Color(0xFFEDEFF3);
  static const lHairline = Color(0xFFDFE2E8);
  static const lText = Color(0xFF1A1C21);
  static const lTextSoft = Color(0xFF525764);
  static const lTextFaint = Color(0xFF656A77);

  // Dark: dark greys #131417..#222429, never pure black; text never pure white.
  static const dBg = Color(0xFF131417);
  static const dSurface = Color(0xFF1A1B1F);
  static const dRaised = Color(0xFF222429);
  static const dSunken = Color(0xFF0F1013);
  static const dHairline = Color(0xFF2E3036);
  static const dText = Color(0xFFE3E5EA);
  static const dTextSoft = Color(0xFFA6AAB3);
  static const dTextFaint = Color(0xFF8A8F99);

  // ------------------------------------------------------------- brand
  static const lBrand = Color(0xFF3A5CC8);
  static const lBrandText = Color(0xFF3556C0);
  static const dBrand = Color(0xFF7F9BEB);
  static const dBrandText = Color(0xFFA2B6F2);

  /// The one amber spark (Play tab, streak flame, XP). Fills and icons;
  /// text on light surfaces uses [lXp].
  static const spark = Color(0xFFFFB703);

  /// Text / icons drawn ON [spark].
  static const onSpark = Color(0xFF1B1300);

  // ---------------------------------------------------------- semantic
  /// Correct: calm green.
  static const lSuccess = Color(0xFF2B7A52);
  static const dSuccess = Color(0xFF6FC397);

  /// Wrong answer / low time: soft muted coral (never alarm red).
  static const lWrong = Color(0xFFA84A35);
  static const dWrong = Color(0xFFEFA28C);

  /// Real errors only (failed send, delete account).
  static const lDanger = Color(0xFFB3261E);
  static const dDanger = Color(0xFFF2B8B5);

  static const lWarning = Color(0xFF875900);
  static const dWarning = Color(0xFFF0C468);
  static const lXp = Color(0xFF875900);
  static const dXp = Color(0xFFFFC23D);
  static const lFlame = Color(0xFF9A5200);
  static const lNight = Color(0xFF5B4BC4);
  static const dNight = Color(0xFFAA9DF0);
  static const lIce = Color(0xFF1D6A8C);
  static const dIce = Color(0xFF90C8E4);
  static const lBot = Color(0xFF5D6370);
  static const dBot = Color(0xFF9BA0AB);

  // ------------------------------------------------------------ on / art
  /// Label on every main (filled) button and on photos / video scrims.
  static const white = Color(0xFFFFFFFF);

  /// Deep ink: text ON bright fills in dark mode (subject pills, white chips).
  static const ink = Color(0xFF0F1013);

  /// Black for scrims and shadows (always used with an alpha).
  static const shade = Color(0xFF000000);

  /// Fully transparent black (gradient ends).
  static const clear = Color(0x00000000);

  /// Picture scrim (bottom of a card picture, under white text) and a soft
  /// shadow, as constants for const decorations.
  static const scrim80 = Color(0xCC000000);
  static const shadow16 = Color(0x29000000);

  /// Old reference colours (logo, notifications, MASTER_PLAN blue).
  static const legacyBlue = Color(0xFF3E7BFA);
  static const logoNavy = Color(0xFF14213D);

  /// Debug-only error strip (developer builds).
  static const debugRed = Color(0xFFB00020);

  /// Design gallery backdrop (developer tool).
  static const galleryBg = Color(0xFF2A2D35);

  // ------------------------------------------------------------ medals
  static const silver = Color(0xFFAEB8C4);
  static const silverLight = Color(0xFFB8C0CC);
  static const bronze = Color(0xFFCD7F32);
  static const diamond = Color(0xFF4FC3F7);
  static const goldLight = Color(0xFFFFE08A);
  static const gold = Color(0xFFFFC94A);
  static const goldPale = Color(0xFFFFE3A3);

  // ------------------------------------------------- yellow note folders
  static const folderBack = Color(0xFFE9A916);
  static const folderFront = Color(0xFFFFC83D);
  static const folderEdge = Color(0xFFFFDA6B);
  static const folderPaper = Color(0xFFEEF1F6);

  // ------------------------------------------------- streak flame tiers
  /// Flame colour by best milestone (3, 7, 14, 30, 50, 66 days).
  static const flame3 = Color(0xFFFFA62B);
  static const flame7 = Color(0xFFFF7A4D);
  static const flame14 = Color(0xFFE8559C);
  static const flame30 = Color(0xFFA66BFF);
  static const flame50 = Color(0xFF4F8CFF);
  static const flame66 = Color(0xFF2EC4B6);

  // ------------------------------------------------------- avatar rings
  static const avatars = <Color>[
    Color(0xFF7F9BEB),
    Color(0xFFDA9262),
    Color(0xFF4CAA7C),
    Color(0xFFB290E5),
    Color(0xFFD57D9B),
    Color(0xFF5AACB7),
  ];

  // --------------------------------------------- lesson figure (plots)
  /// Curve colours of lesson figures: light theme, then dark theme.
  static const plotLight = <Color>[
    Color(0xFF2563EB),
    Color(0xFF7C3AED),
    Color(0xFF0F766E),
    Color(0xFFB45309),
    Color(0xFFBE185D),
    Color(0xFF15803D),
  ];
  static const plotDark = <Color>[
    Color(0xFF60A5FA),
    Color(0xFFA78BFA),
    Color(0xFF2DD4BF),
    Color(0xFFFBBF24),
    Color(0xFFF472B6),
    Color(0xFF4ADE80),
  ];

  // ---------------------------------------- university module accents
  /// 12 module accents (MASTER_PLAN 9), university modules only.
  static const moduleAccents = <Color>[
    Color(0xFF3E7BFA),
    Color(0xFF2EC4B6),
    Color(0xFF2FA86B),
    Color(0xFFA3C93A),
    Color(0xFFE0A937),
    Color(0xFFF28C38),
    Color(0xFFE8604C),
    Color(0xFFE86AA6),
    Color(0xFFB07CF0),
    Color(0xFF7C8CF8),
    Color(0xFF38BDF8),
    Color(0xFF9AA5B1),
  ];

  // ------------------------------------------------------------ subjects
  // Calm tuned tones (hue kept, saturation lowered): light = white text on
  // it AA and it reads as text on light surfaces; dark = ink on it AA and it
  // reads as text on dark surfaces (test/fhemt/subject_palette_test.dart).
  static const mathsL = Color(0xFF944918), mathsD = Color(0xFFDA9262);
  static const physicsL = Color(0xFF225DCE), physicsD = Color(0xFF759ADF);
  static const chemistryL = Color(0xFF7C3ADF), chemistryD = Color(0xFFB290E5);
  static const svtL = Color(0xFF276849), svtD = Color(0xFF4CAA7C);
  static const arabicL = Color(0xFF725B24), arabicD = Color(0xFFC2A45E);
  static const frenchL = Color(0xFF29576E), frenchD = Color(0xFF619FBA);
  static const englishL = Color(0xFFA82A55), englishD = Color(0xFFD57D9B);
  static const philosophyL = Color(0xFF595DA9), philosophyD = Color(0xFFADB1EC);
  static const historyGeoL = Color(0xFF825B3C), historyGeoD = Color(0xFFB69072);
  static const islamicL = Color(0xFF31665F), islamicD = Color(0xFF58A49A);
  static const tamazightL = Color(0xFF9C3A2F), tamazightD = Color(0xFFCF827C);
  static const generalL = Color(0xFF3D5CB8), generalD = Color(0xFF829CE2);

  // ---------------------------------------------- old app (KampusColors)
  // --------------------------------------------------------- skill map
  /// The 4 calm colours of the brain skill map (no red, ever): grey, soft
  /// blue, teal, green. Same in light and dark (they sit on the surface).
  static const skillNew = Color(0xFFB8BEC6);
  static const skillLearning = Color(0xFF8DB8E0);
  static const skillGettingThere = Color(0xFF5AAE9F);
  static const skillSolid = Color(0xFF3F9A6B);

  static const lAccentAlt = Color(0xFF5B5BD6);
  static const dAccentAlt = Color(0xFF8E97F0);
  static const lCommunity = Color(0xFF875900);
  static const dCommunity = Color(0xFFF0C468);
}
