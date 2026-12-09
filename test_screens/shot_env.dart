// Where and how the founder screenshot tests write their pictures, from
// --dart-define (all optional; nothing set = the old behaviour):
//   SHOT_OUT=C:/kampuslink/docs/claude/screens_colours   folder
//   SHOT_PREFIX=before_                                   file name prefix
//   SHOT_DARK=true                                        dark theme (+ "_dark")
// Used for the colour pass before/after pictures (docs/claude/COLOURS.md).
// Not a test file itself (no _test suffix).

import 'package:flutter/material.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

const shotOut = String.fromEnvironment('SHOT_OUT');
const shotPrefix = String.fromEnvironment('SHOT_PREFIX');
const shotDark = bool.fromEnvironment('SHOT_DARK');

/// [fallback] unless SHOT_OUT is given.
String shotDir(String fallback) => shotOut.isEmpty ? fallback : shotOut;

/// File name (no folder, no .png) of a picture.
String shotName(String name) => '$shotPrefix$name${shotDark ? '_dark' : ''}';

/// The Phase 2 theme, light or dark (SHOT_DARK).
ThemeData shotTheme() => shotDark ? FhemtTheme.dark() : FhemtTheme.light();

/// The app's root theme (older pages), light or dark (SHOT_DARK).
ThemeData shotAppTheme() => shotDark ? AppTheme.dark : AppTheme.light;
