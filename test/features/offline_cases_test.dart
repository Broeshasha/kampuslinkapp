import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/app.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart' show bacStreamProvider, daily5ProgressKey;
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';
import 'package:kampuslink/data/unlock/unlock_stages.dart';
import 'package:kampuslink/features/daily5/daily5_page.dart';
import 'package:kampuslink/features/night_battle/nb_game_page.dart';
import 'package:kampuslink/features/night_battle/nb_session.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/offline_banner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Offline audit (founder, 5 Dec): network off (connectivity faked) and the
/// HTTP layer throwing SocketException. Never a blank screen, an endless
/// spinner or a crash; what needs the internet says so with «Try again».

const _offlineStrip = "You're offline · showing what's saved on your phone";

Widget _app(Widget child, {String lang = 'en'}) => MaterialApp(
  locale: Locale(lang),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

Map<String, Object?> _daily5Doc() => {
  'questions': [
    for (var i = 0; i < 5; i++)
      {
        'id': 'q:$i',
        'subject': 'svt',
        'correct': 0,
        'en': {
          'prompt': 'Question number $i',
          'options': ['Yes', 'No'],
          'solution': 'Because.',
        },
      },
  ],
};

void main() {
  group('Daily 5', () {
    late SharedPreferences prefs;
    late AppDatabase db;
    var fetches = 0;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase(NativeDatabase.memory());
      fetches = 0;
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester t, {String? stream = 'se'}) async {
      final repo = CoreLoopRepository(
        fetch: (url) async {
          fetches++;
          throw const SocketException('offline');
        },
        outbox: OutboxRepository(db),
        cache: PrefsCoreLoopCache(prefs),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            connectivityProvider.overrideWith((ref) => Stream.value(false)),
            coreLoopRepositoryProvider.overrideWithValue(repo),
            bacStreamProvider.overrideWithValue(stream),
          ],
          child: _app(const Daily5Page()),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
    }

    testWidgets('not downloaded + offline: clear words + Try again', (t) async {
      await pump(t);
      expect(
        find.text("Today's challenge needs the internet once, then it works offline."),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Start the first lesson'), findsOneWidget);
      final before = fetches;
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(fetches, greaterThan(before));
      expect(t.takeException(), isNull);
    });

    testWidgets('nothing reachable: fits a small phone with big text, upright and lying', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      t.view.devicePixelRatio = 1;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(t.view.reset);
      for (final size in const [Size(320, 568), Size(640, 320)]) {
        t.view.physicalSize = size;
        await pump(t);
        expect(find.text('Start the first lesson'), findsOneWidget);
        expect(t.takeException(), isNull, reason: '$size');
        await t.pumpWidget(const SizedBox());
      }
    });

    testWidgets("stream not known, or without files: never the SE questions", (t) async {
      final day = CoreLoopRepository(
        fetch: (_) async => Uint8List(0),
        outbox: OutboxRepository(db),
      ).algiersDay();
      await prefs.setString('core_loop_cache:v1/daily5/se/$day.json', jsonEncode(_daily5Doc()));
      for (final stream in [null, 'xx']) {
        await pump(t, stream: stream);
        expect(find.textContaining('Question number'), findsNothing);
        expect(find.text('Try again'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('no file of today: yesterday\'s is played, and a closed app resumes the same 5', (t) async {
      final repo = CoreLoopRepository(fetch: (_) async => Uint8List(0), outbox: OutboxRepository(db));
      final d = DateTime.parse('${repo.algiersDay()}T00:00:00Z').subtract(const Duration(days: 1));
      final yesterday = d.toIso8601String().substring(0, 10);
      await prefs.setString('core_loop_cache:v1/daily5/se/$yesterday.json', jsonEncode(_daily5Doc()));
      await pump(t);
      expect(find.textContaining('Question number 0'), findsWidgets);
      await t.pumpWidget(const SizedBox());
      // one answer given, then today's file arrives
      await prefs.setString(daily5ProgressKey, jsonEncode({'day': repo.algiersDay(), 'answers': [0]}));
      final other = jsonEncode(_daily5Doc()).replaceAll('Question number', 'Other question');
      await prefs.setString('core_loop_cache:v1/daily5/se/${repo.algiersDay()}.json', other);
      await pump(t);
      expect(find.textContaining('Question number 1'), findsWidgets);
      expect(find.textContaining('Other question'), findsNothing);
    });

    testWidgets('already downloaded: plays offline', (t) async {
      final day = CoreLoopRepository(
        fetch: (_) async => Uint8List(0),
        outbox: OutboxRepository(db),
      ).algiersDay();
      await prefs.setString(
        'core_loop_cache:v1/daily5/se/$day.json',
        jsonEncode(_daily5Doc()),
      );
      await pump(t);
      expect(find.textContaining('Question number 0'), findsWidgets);
      expect(find.text('Try again'), findsNothing);
    });
  });

  testWidgets('Night Battle offline: no endless spinner, Try again after 5 s', (
    t,
  ) async {
    var connects = 0;
    final session = NbSession(
      gameId: 'nb-1',
      connect: (u) async {
        connects++;
        throw const SocketException('offline');
      },
      token: () => 'tok',
      userId: 'user-1',
      now: DateTime.now,
    );
    await session.start();
    await t.pumpWidget(_app(NbGameView(session: session)));
    // games polish 9 Dec: a calm moon + breathing dot, no spinner
    expect(find.byKey(const ValueKey('nb-connecting')), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    expect(find.text('No connection. Night Battle needs the internet'), findsOneWidget);
    final before = connects;
    await t.tap(find.text('Try again'));
    await t.pump();
    expect(connects, greaterThan(before));
    session.dispose();
    await t.pumpWidget(const SizedBox());
  });

  group('whole app offline', () {
    Future<void> pumpOffline(WidgetTester t, Map<String, Object> saved) async {
      SharedPreferences.setMockInitialValues(saved);
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            connectivityProvider.overrideWith((ref) => Stream.value(false)),
            onboardingStatusProvider.overrideWithValue(OnboardingStatus.done),
            phase2FlagsProvider.overrideWithValue(
              const Phase2Flags(homeV2: true, channels: true, newLook: true),
            ),
          ],
          child: const KampusLinkApp(),
        ),
      );
      await t.pumpAndSettle();
    }

    final saved = <String, Object>{
      // a new student right after onboarding: unlock stage 1
      unlockKey: jsonEncode({
        'installed': '2026-12-05',
        'stage': 1,
        'everything': false,
        'study_days': <String>[],
      }),
      // joined in onboarding (saved on the phone, maybe not sent yet)
      myChannelsKey: jsonEncode({'se-physics': false}),
      myChannelsPendingKey: jsonEncode({
        'se-physics': {'join': true, 'push': null, 'seq': 1},
      }),
      'channels_cache:v1/channels/index.json': jsonEncode({
        'channels': [
          {
            'id': 'se-physics',
            'kind': 'subject',
            'stream': 'se',
            'subject': 'physics',
            'name': {'en': 'Physics · SE', 'ar': 'الفيزياء', 'fr': 'Physique'},
          },
        ],
      }),
    };

    // The shelf Home (Home v2): the joined channels are the "Your channels"
    // shelf, built from what is saved on the phone (no network).
    final channelsShelf = find.byKey(const ValueKey('shelf-your_channels'));
    final physicsItem = find.byKey(const ValueKey('item-channel:se-physics'));

    testWidgets(
      'Home (stage 1) shows the channels joined in onboarding + the strip',
      (t) async {
        await pumpOffline(t, saved);
        // the Home itself, not its loading skeleton or a spinner
        expect(find.byKey(const ValueKey('home-feed')), findsOneWidget);
        expect(find.byKey(const ValueKey('home-skeleton')), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        await t.scrollUntilVisible(
          physicsItem,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(channelsShelf, findsOneWidget);
        expect(
          find.descendant(of: physicsItem, matching: find.textContaining('Physics')),
          findsWidgets,
        );
        expect(find.text(_offlineStrip), findsOneWidget);
        expect(find.byType(OfflineBanner), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('the strip stays on pages opened over the tabs', (t) async {
      await pumpOffline(t, saved);
      GoRouter.of(t.element(find.byKey(const ValueKey('home-feed')))).push('/channels');
      await t.pumpAndSettle();
      expect(find.text('My channels'), findsWidgets);
      expect(find.text(_offlineStrip), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
