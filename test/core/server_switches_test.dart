// Founder, 26 Dec: after this build nobody codes. Every new feature is
// switched from the server (app_config, sent inside the catalog) and a phone
// follows it at its next sync, without a new build. These tests go through the
// REAL chain: catalog from the server -> phone database -> switches -> screen.
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/app_config.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/clips/clip_providers.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/modules/module_repository.dart';
import 'package:kampuslink/data/prompts/play_review.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/social/notes.dart' show notesPublicProvider;
import 'package:kampuslink/features/social/buddy_home_card.dart';
import 'package:kampuslink/features/social/buddy_profile_section.dart';
import 'package:kampuslink/features/social/notes_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notif_v2_test.dart' show FakePlatform;
import '../social/buddy_test.dart' as buddy;

/// What the server sends today for one account.
Map<String, dynamic> catalog(Map<String, dynamic> config, {List<(int, String)> modules = const []}) => {
  'config': {'min_supported_build': 1, ...config},
  'me': {'track': 'bac', 'academic_year': '3AS'},
  'modules': [
    for (final (id, name) in modules) {'id': id, 'name': name, 'icon': 'book', 'semester': null},
  ],
};

void main() {
  late AppDatabase db;
  late buddy.FakeSocial server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    buddy.prefs = await SharedPreferences.getInstance();
    buddy.platform = FakePlatform();
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    server = buddy.FakeSocial(buddy.listJson(buddies: [buddy.buddyJson()]))
      ..answers['notes_folders'] = <String, dynamic>{'ok': true, 'total': 0, 'folders': const []};
  });
  tearDown(() => db.close());

  Future<ProviderContainer> start(WidgetTester t) async {
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(), // = the app starts again
        overrides: [
          // everything of the buddy test, but the switches stay the real ones
          ...buddy.overrides(server, flags: false),
          appDatabaseProvider.overrideWithValue(db),
          isSignedInProvider.overrideWithValue(true),
          packageInfoProvider.overrideWith(
            (ref) async => PackageInfo(
              appName: 'Fhemt',
              packageName: 'com.kampuslink.kampuslink',
              version: '1.4.3',
              buildNumber: '23',
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          locale: const Locale('fr'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  UpdateAvailableBanner(),
                  BuddyHomeCard(),
                  BuddyProfileSection(),
                  NotesProfileSection(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return ProviderScope.containerOf(t.element(find.byType(Scaffold)));
  }

  /// A sync brings [config].
  Future<void> sync(WidgetTester t, ProviderContainer c, Map<String, dynamic> config) async {
    await c.read(catalogProvider.notifier).apply(catalog(config), 'h');
    await t.pumpAndSettle();
  }

  final buddies = find.byKey(const ValueKey('me-buddies'));
  final notes = find.byKey(const ValueKey('me-notes'));
  final update = find.byIcon(Icons.system_update_rounded);

  void expectOnly(ProviderContainer c, String? on, String why) {
    expect(buddies, on == 'social_buddy' ? findsOneWidget : findsNothing, reason: why);
    expect(notes, on == 'social_notes' ? findsOneWidget : findsNothing, reason: why);
    expect(update, on == 'latest_build' ? findsOneWidget : findsNothing, reason: why);
    expect(c.read(lessonClipsOnProvider), on == 'lesson_clips', reason: why);
    expect(c.read(reviewPromptOnProvider), on == 'review_prompt_on', reason: why);
    expect(c.read(notesPublicProvider), isFalse, reason: why);
  }

  testWidgets('nothing known (new phone, offline), missing keys, or false: all invisible, no request', (t) async {
    final c = await start(t);
    expectOnly(c, null, 'nothing known');
    for (final config in [
      <String, dynamic>{},
      {
        'social_buddy': false,
        'social_notes': false,
        'lesson_clips': false,
        'review_prompt_on': false,
        'latest_build': 0,
      },
      {'social_buddy': 'yes', 'social_notes': 1, 'lesson_clips': null, 'review_prompt_on': 'on', 'latest_build': 'x'},
    ]) {
      await sync(t, c, config);
      expectOnly(c, null, '$config');
    }
    expect(server.calls, isEmpty);
    expect(t.takeException(), isNull);
  });

  for (final (key, on, off) in <(String, Object, Object)>[
    ('social_buddy', true, false),
    ('social_notes', true, false),
    ('lesson_clips', true, false),
    ('review_prompt_on', true, false),
    ('latest_build', 24, 0),
  ]) {
    testWidgets('$key: one sync turns it on, alone; it stays offline; one sync turns it off', (t) async {
      var c = await start(t);
      await sync(t, c, {key: on});
      expectOnly(c, key, 'on');
      // the app is closed and opened again without network: the last value
      c = await start(t);
      expectOnly(c, key, 'opened offline');
      await sync(t, c, {key: off});
      expectOnly(c, null, 'off');
      await sync(t, c, {key: on});
      await sync(t, c, const {}); // the row was removed on the server
      expectOnly(c, null, 'missing');
      expect(t.takeException(), isNull);
    });
  }

  test('practice and papers of the new subjects: shown unless the server says false', () {
    for (final v in [null, true, 'x']) {
      expect(Phase2Flags.fromConfig({'v2_practice_exams': ?v}, 'u1').v2Practice, isTrue, reason: '$v');
    }
    expect(Phase2Flags.fromConfig(null, 'u1').v2Practice, isTrue);
    expect(Phase2Flags.fromConfig({'v2_practice_exams': false}, 'u1').v2Practice, isFalse);
  });

  test('subjects come from the server list only: LP opens, Islamic sciences stays out until it is sent', () async {
    final repo = ModuleRepository(db);
    List<Map<String, dynamic>> rows(List<int> ids) => [
      for (final id in ids) {'module_id': id, 'name': 'S$id', 'semester': null, 'version': 0, 'lessons': 0},
    ];
    const lp = [3005, 3007, 3009, 3025, 3026, 3027, 3029, 3030, 3031];
    await repo.saveServerList(rows(lp));
    Future<List<int>> shown() async => [for (final m in await repo.watchModules().first) m.id]..sort();
    expect(await shown(), lp); // the three complements are subjects of their own
    await repo.saveServerList(rows([...lp, 3028]));
    expect(await shown(), contains(3028)); // no build needed the day it opens
    await repo.saveServerList(rows(lp));
    expect(await shown(), isNot(contains(3028))); // and closed again
  });
}
