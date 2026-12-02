// Founder screenshots of the REAL 1.5.0 onboarding flow (not the design
// gallery): stream -> username -> first match -> result -> reminder, Arabic
// and French, 360x780. The server and the CDN are faked; the questions are
// the live first match file (fixtures/starter_se.json, public CDN copy).
//
//   flutter test test_screens/onboarding_flow_test.dart --update-goldens
//
// Writes docs/claude/screens/flow_<step>_<lang>.png.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/errors/result.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/features/onboarding/fhemt_onboarding.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  await _font('NotoSans', [
    'assets/fonts/NotoSans-Regular.ttf',
    'assets/fonts/NotoSans-Bold.ttf',
  ]);
  await _font('NotoSansMath', ['assets/fonts/NotoSansMath-Regular.ttf']);
  await _font('NotoSansSymbols', ['assets/fonts/NotoSansSymbols-Regular.ttf']);
  await _font('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
  final emoji = File('C:/Windows/Fonts/seguiemj.ttf');
  if (emoji.existsSync()) {
    final loader = FontLoader('NotoColorEmoji')
      ..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())));
    await loader.load();
  }
}

class _Api implements KampusApi {
  final calls = <String>[];

  @override
  Future<List<String>> suggestUsernames() async => [
    'swift_comet42',
    'calm_prism07',
    'bold_atom11',
  ];

  @override
  Future<Map<String, dynamic>> setBacProfile({
    required String stream,
    required String year,
    required int? wilaya,
    required String language,
    String? username,
  }) async {
    calls.add('set_bac_profile $stream $year $wilaya $username');
    return {'ok': true};
  }

  @override
  Future<void> setReminderSlot(String? slot) async => calls.add('slot $slot');

  @override
  Future<Map<String, dynamic>> setStudyLevel(
    String year,
    int? semester,
  ) async => {};

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Outbox implements OutboxRepository {
  final kinds = <String>[];

  @override
  Future<String> enqueue(
    String kind,
    Map<String, Object?> payload, {
    String? replaceKey,
  }) async {
    kinds.add(kind);
    return 'op${kinds.length}';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The real level save also refreshes the feed, catalog and sync: not
/// part of these pictures.
class _Level extends StudyLevelController {
  @override
  StudyLevel build() => const StudyLevel();

  @override
  Future<Result<void>> save(String year, int? semester) async {
    state = StudyLevel(year: year, semester: semester);
    return const Ok(null);
  }
}

void main() {
  setUpAll(_loadFonts);
  final starter = File('test_screens/fixtures/starter_se.json')
      .readAsBytesSync();

  for (final lang in ['ar', 'fr']) {
    testWidgets('onboarding flow $lang', (t) async {
      t.view.physicalSize = const Size(360 * 2, 780 * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // test_screens/ is not test/: the analyzer does not see a test here
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final api = _Api();
      final outbox = _Outbox();
      var home = false;
      final s = FhemtStrings(lang);
      final qs = jsonDecode(utf8.decode(starter))['questions'] as List;

      Future<void> shot(String step) => expectLater(
        find.byType(FhemtOnboardingFlow),
        matchesGoldenFile('../docs/claude/screens/flow_${step}_$lang.png'),
      );

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            kampusApiProvider.overrideWithValue(api),
            studyLevelProvider.overrideWith(_Level.new),
            onboardingOptionsProvider.overrideWith(
              (ref) async => {
                'bac': {
                  'streams': [
                    {'code': 'SE', 'id': 74, 'name': 'SE', 'active': true},
                    {'code': 'M', 'id': 75, 'name': 'M', 'active': true},
                  ],
                  'years': [
                    {'year': '3AS', 'position': 1},
                  ],
                },
              },
            ),
            coreLoopRepositoryProvider.overrideWithValue(
              CoreLoopRepository(
                outbox: outbox,
                now: () => DateTime.utc(2026, 12, 15, 17),
                fetch: (url) async {
                  if (url.path.endsWith('/v1/starter/se.json')) {
                    return Uint8List.fromList(starter);
                  }
                  throw Exception('404');
                },
              ),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: FhemtOnboardingFlow(
              onFinish: () async => home = true,
              onUniversity: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await shot('1-stream');

      await t.tap(find.text(s.streamSE));
      await t.pumpAndSettle();
      await shot('2-username');

      await t.tap(find.text('@calm_prism07'));
      await t.tap(find.text(s.start));
      for (var i = 0; i < 30 && find.text('1/5').evaluate().isEmpty; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pump(const Duration(milliseconds: 300));
      expect(api.calls.first, 'set_bac_profile SE 3AS null calm_prism07');
      await shot('3-match-question');

      for (var i = 0; i < qs.length; i++) {
        final q = qs[i] as Map;
        final side = (q[lang] ?? q['ar']) as Map;
        final options = (side['options'] as List).cast<String>();
        final order = (q['option_order'] as List).cast<int>();
        // 4 right, the last one wrong (the shown order is shuffled)
        final right = order.indexOf(q['correct'] as int);
        final pick = i == qs.length - 1 ? (right + 1) % options.length : right;
        await t.tap(find.text(options[order[pick]]).last);
        await t.pump(const Duration(milliseconds: 300));
        if (i == 0) await shot('4-match-answered');
        await t.pump(const Duration(milliseconds: 1200));
      }
      await t.pumpAndSettle();
      expect(outbox.kinds, contains('first_match_done'));
      await shot('5-result');

      await t.tap(find.byType(FilledButton).first);
      await t.pumpAndSettle();
      await shot('6-reminder');

      await t.tap(find.text(s.notNow));
      await t.pumpAndSettle();
      expect(api.calls.last, 'slot null');
      expect(home, isTrue);
    });
  }
}
