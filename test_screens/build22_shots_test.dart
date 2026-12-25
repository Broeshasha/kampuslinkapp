// Founder screenshots of build +22 (SAMPLE clip picture, fake player and
// server), 320x640, Arabic and French:
//   flutter test test_screens/build22_shots_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_build22/ (never committed).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/clips/clip_files.dart';
import 'package:kampuslink/data/clips/clip_providers.dart';
import 'package:kampuslink/data/clips/lesson_clips.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/tech_option.dart';
import 'package:kampuslink/data/providers.dart' show appDatabaseProvider;
import 'package:kampuslink/features/lesson/lesson_clip_view.dart';
import 'package:kampuslink/features/modules/tech_option_sheet.dart';
import 'package:kampuslink/features/profile/share_app.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/lesson_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_harness.dart' show loadShotFonts;
import 'shot_env.dart';

final _out = shotDir('C:/kampuslink/docs/claude/screens_build22');

class _Files implements ClipFiles {
  _Files(this.png);
  final Uint8List png;
  @override
  Future<String?> savedVideo(LessonClip c) async => null;
  @override
  Future<Uint8List?> savedPoster(LessonClip c) async => png;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Auth extends AuthController {
  @override
  AuthView build() => const AuthView.user('u1');
}

/// A drawn "cell", 16:9.
Future<Uint8List> _poster() async {
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  c.drawRect(const Rect.fromLTWH(0, 0, 640, 360), Paint()..color = const Color(0xFFE8F1EC));
  c.drawOval(const Rect.fromLTWH(140, 50, 360, 260), Paint()..color = const Color(0xFFB9DCC8));
  c.drawCircle(const Offset(330, 185), 58, Paint()..color = const Color(0xFF5B8C74));
  final i = await r.endRecording().toImage(640, 360);
  return (await i.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(loadShotFonts);
  late SharedPreferences prefs;
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  final clip = LessonClip.parse('SVT-C01', {
    'video': 'lesson-clips/svt/SVT-C01.mp4',
    'poster': 'lesson-clips/svt/SVT-C01.jpg',
    'bytes': 620000,
    'hash': '1a2b3c4d',
  })!;

  for (final lang in ['ar', 'fr']) {
    testWidgets('build 22 $lang', (t) async {
      t.view.physicalSize = const Size(640, 1280);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      final png = (await t.runAsync(_poster))!;
      Future<void> shot(Widget home, String name) async {
        await t.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              sharedPrefsProvider.overrideWithValue(prefs),
              appDatabaseProvider.overrideWithValue(db),
              authControllerProvider.overrideWith(_Auth.new),
              clipFilesProvider.overrideWithValue(_Files(png)),
              clipAutoDataProvider.overrideWithValue(() async => false), // mobile data
              isTmStudentProvider.overrideWithValue(true),
              techOptionRpcProvider.overrideWithValue(
                (_, _) async => {'needed': true, 'option': null, 'options': techOptionCodes},
              ),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: shotTheme(),
              locale: Locale(lang),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(body: SafeArea(child: home)),
            ),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 300));
        }
        await t.runAsync(() async {
          for (final e in find.byType(Image).evaluate()) {
            await precacheImage((e.widget as Image).image, e);
          }
        });
        await t.pump(const Duration(milliseconds: 300));
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_out/${shotName('${name}_$lang')}.png'));
        expect(t.takeException(), isNull);
      }

      final text = lang == 'ar'
          ? 'الخلية هي الوحدة البنيوية والوظيفية للكائن الحي، ويحيط بها غشاء هيولي.'
          : 'La cellule est l’unité structurale et fonctionnelle du vivant, entourée d’une membrane.';
      await shot(
        LessonView(
          language: lang,
          blocks: [
            for (var i = 0; i < 4; i++) {'id': 'b$i', 'type': 'paragraph', 'content': text},
          ],
          afterBlock: (_, i) => i == 1 ? LessonClipView(clip: clip) : null,
        ),
        'lesson_clip_mobile_data',
      );
      await shot(ListView(children: const [TechOptionStudyRow()]), 'technology_option');
      await shot(ListView(children: const [ShareAppTile(), RateOnPlayTile()]), 'settings_play_link');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      await t.runAsync(db.close);
    });
  }
}
