import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/games/duel_pool.dart';
import 'package:kampuslink/data/games/games_providers.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:kampuslink/ui/fhemt/games_strings.dart';
import 'package:kampuslink/features/games/games_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/games/world_map_view.dart';
import 'package:kampuslink/ui/fhemt/shell_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const english = 3007;
const _manifest = 'v1/m/3007/7027-0123456789abcdef/manifest.json';

/// English as the CDN ships it: lessons in ar + en, every chapter pool a
/// mix of card / quiz / set items (shape of v1/m/3007 manifest + blobs).
Map<String, dynamic> _englishBundle() => {
  'module': {'id': english, 'name': 'اللغة الإنجليزية', 'academic_year': '3AS'},
  'version': 7027,
  'languages': ['ar', 'en'],
  'lessons': [
    for (final l in [1, 2])
      {
        'id': 650 + l,
        'position': 100 + l,
        'source_lang': 'ar',
        'unit': {
          'number': 1,
          'ref': 'chapter_01',
          'title': {'ar': 'ورقة الإنجليزية', 'en': 'The English paper'},
        },
        'i18n': {
          'ar': {'title': 'درس $l', 'blocks': <Object?>[]},
          'en': {'title': 'Lesson $l', 'blocks': <Object?>[]},
        },
        'cards': [
          for (var c = 0; c < 4; c++)
            {
              'id': 5190 + l * 10 + c,
              'position': c,
              'i18n': {
                'ar': {'front': 'بطاقة $l$c', 'back': 'جواب $l$c\nشرح'},
                'en': {'front': 'Card $l$c?', 'back': 'answer $l$c\nwhy'},
              },
            },
        ],
        'questions': [
          for (var q = 0; q < 8; q++)
            {
              'id': 7000 + l * 100 + q,
              'kind': 'mcq',
              'correct_index': 2,
              'position': q,
              'i18n': {
                'ar': {
                  'prompt': 'سؤال $l.$q؟',
                  'options': ['8', '12', '15 $q', '20'],
                  'explanation': 'لأن',
                },
                'en': {
                  'prompt': 'Question $l.$q?',
                  'options': ['8', '12', '15 $q', '20'],
                  'explanation': 'because',
                },
              },
            },
        ],
      },
  ],
  'sets': <Object?>[],
  'resources': <Object?>[],
  'glossary': <Object?>[],
};

List<Map<String, Object?>> _englishPool() => [
  for (final l in [1, 2])
    for (var q = 0; q < 8; q++)
      {
        'id': 'q:${7000 + l * 100 + q}',
        'src': 'quiz',
        'kind': q.isEven ? 'concept' : 'short_calc',
        'level': 1 + q % 3,
        'question_id': 7000 + l * 100 + q,
        'chapter_ref': 'chapter_01',
        'duel_ok': true,
        'timer': 20,
      },
  for (final l in [1, 2])
    for (var c = 0; c < 4; c++)
      {
        'id': 'c:${5190 + l * 10 + c}',
        'src': 'card',
        'kind': 'recall',
        'level': 1,
        'card_id': 5190 + l * 10 + c,
        'option_cards': [
          for (var k = 0; k < 4; k++) 5190 + l * 10 + (c + k) % 4,
        ],
        'correct': 0,
        'chapter_ref': 'chapter_01',
        'duel_ok': true,
        'timer': 10,
      },
];

Future<Uint8List> Function(Uri url) _cdnGet({required bool hasPool}) {
  final blob = utf8.encode(jsonEncode({'entries': _englishPool()}));
  final sha = sha256.convert(blob).toString();
  final manifest = utf8.encode(
    jsonEncode({
      'duels': [
        if (hasPool)
          {
            'chapter_ref': 'chapter_01',
            'path': 'v1/b/$sha.json',
            'sha256': sha,
          },
      ],
    }),
  );
  return (url) async => Uint8List.fromList(
    url.path.endsWith('manifest.json') ? manifest : blob,
  );
}

DuelPoolStore _cdn(AppDatabase db, {required bool hasPool, String? Function()? path}) => DuelPoolStore(
  db: db,
  manifestPath: (_) => path == null ? _manifest : path(),
  get: _cdnGet(hasPool: hasPool),
);

Future<Widget> _tab(
  AppDatabase db, {
  required bool hasPool,
  String lang = 'en',
  String? Function()? path,
  int moduleId = english,
  DuelPoolStore? store,
  SyncState? sync,
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      duelPoolStoreProvider.overrideWithValue(store ?? _cdn(db, hasPool: hasPool, path: path)),
      if (sync != null) syncControllerProvider.overrideWith(() => _FixedSync(sync)),
      phase2FlagsProvider.overrideWithValue(const Phase2Flags(worldMap: true)),
      connectivityProvider.overrideWith((ref) => Stream.value(true)),
    ],
    child: MaterialApp(
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: GamesPlayTab(key: ValueKey(moduleId), moduleId: moduleId)),
    ),
  );
}

class _FixedSync extends SyncController {
  _FixedSync(this.fixed);
  final SyncState fixed;
  @override
  SyncState build() => fixed;
}

void main() {
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await BundleImporter(db).importBundle(_englishBundle());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  for (final lang in ['en', 'ar']) {
    testWidgets('English Play shows the world map with its pool ($lang)', (
      tester,
    ) async {
      await tester.pumpWidget(await _tab(db, hasPool: true, lang: lang));
      await settle(tester);
      expect(find.byType(WorldMapView), findsOneWidget);
      expect(find.text(ShellStrings(lang).gamesSoon), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a subject with no game content: coming soon + Notify me', (
    tester,
  ) async {
    await tester.pumpWidget(await _tab(db, hasPool: false));
    await settle(tester);
    const s = ShellStrings('en');
    expect(find.byType(WorldMapView), findsNothing);
    expect(find.text(s.gamesSoon), findsOneWidget);
    await tester.tap(find.text(s.notifyMe));
    await tester.pump();
    expect(find.text(s.notifyDone), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('games_notify_$english'), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a draft subject (French 3009: no lessons, not published): coming soon, no spinner', (
    tester,
  ) async {
    await tester.pumpWidget(await _tab(db, hasPool: false, path: () => null, moduleId: 3009));
    await settle(tester);
    expect(find.text(ShellStrings('en').gamesSoon), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('published after the first look (Arabic 3008, 5 Dec): the map comes', (
    tester,
  ) async {
    String? path;
    await tester.pumpWidget(await _tab(db, hasPool: true, path: () => path));
    await settle(tester);
    expect(find.text(const ShellStrings('en').gamesSoon), findsOneWidget);
    // app_open now sends the manifest path: «Retry» (or the next visit)
    // builds the worlds; never stuck for the session
    path = _manifest;
    await tester.tap(find.byKey(const ValueKey('games-soon-retry')));
    await settle(tester);
    expect(find.byType(WorldMapView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lessons still downloading: a calm line with the progress, not «coming soon»', (tester) async {
    await tester.pumpWidget(
      await _tab(
        db,
        hasPool: true,
        sync: const SyncState(downloading: {english}, progress: {english: (done: 1, total: 2)}),
        store: DuelPoolStore(db: db, manifestPath: (_) => _manifest, get: (_) async => throw StateError('x')),
      ),
    );
    await settle(tester);
    const g = GamesStrings('en');
    expect(find.text(g.lessonsDownloading), findsOneWidget);
    expect(find.text(g.lessonsProgress(1, 2)), findsOneWidget);
    expect(find.text(const ShellStrings('en').gamesSoon), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('game files failed: «did not load» + Retry, Retry brings the map', (tester) async {
    var down = true;
    final good = _cdnGet(hasPool: true);
    final store = DuelPoolStore(
      db: db,
      manifestPath: (_) => _manifest,
      get: (url) => down ? throw StateError('HTTP 503') : good(url),
    );
    await tester.pumpWidget(await _tab(db, hasPool: true, store: store));
    await settle(tester);
    const g = GamesStrings('en');
    expect(find.text(g.gamesFailed), findsOneWidget);
    expect(find.text(const ShellStrings('en').gamesSoon), findsNothing);
    down = false;
    await tester.tap(find.text(g.retry));
    await settle(tester);
    expect(find.byType(WorldMapView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
