// Founder screenshots for the colour pass (docs/claude/COLOURS.md): the real
// subject page (physics, Lessons tab, games switch on) on a filled local
// database (old_screens_data.dart). Arabic, 360x800, light (+ dark with
// --dart-define=SHOT_DARK=true). SAMPLE lessons for the picture only.
//   flutter test test_screens/colours_subject_test.dart --update-goldens
//     --dart-define=SHOT_OUT=C:/kampuslink/docs/claude/screens_colours
//     --dart-define=SHOT_PREFIX=after_
// Pictures are never committed.

import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_repository.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/modules/module_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'old_screens_data.dart';
import 'shot_env.dart';

Future<void> _font(String family, List<String> assets) async {
  final loader = FontLoader(family);
  for (final a in assets) {
    loader.addFont(rootBundle.load(a));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ]);
  await _font('NotoSans', ['assets/fonts/NotoSans-Regular.ttf', 'assets/fonts/NotoSans-Bold.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
}

final _out = shotDir('C:/kampuslink/docs/claude/screens_colours');

void main() {
  setUpAll(_loadFonts);
  for (final lang in ['ar']) {
    testWidgets('subject page $lang', (t) async {
      t.view.physicalSize = const Size(360, 800) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      addTearDown(db.close);
      await seedModules(db);
      await seedPhysics(db);
      await seedExam(db, status: AttemptStatus.finished);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(p),
            appDatabaseProvider.overrideWithValue(db),
            connectivityProvider.overrideWith((ref) => Stream.value(true)),
            isSignedInProvider.overrideWithValue(true),
            isGuestProvider.overrideWithValue(false),
            catalogValueProvider.overrideWithValue(null),
            isBacProvider.overrideWithValue(true),
            phase2FlagsProvider.overrideWithValue(const Phase2Flags(worldMap: true, channels: true)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: shotAppTheme(),
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const FhemtLook(forceReduceMotion: true, child: ModulePage(moduleId: physicsModule)),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(t.takeException(), isNull);
      if (autoUpdateGoldenFiles) {
        Directory(_out).createSync(recursive: true);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile(Uri.file('$_out/${shotName('subject_physics_$lang')}.png')),
        );
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    });
  }
}
