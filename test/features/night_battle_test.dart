import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/features/daily5/fhemt_frame.dart';
import 'package:kampuslink/features/night_battle/nb_game_page.dart';
import 'package:kampuslink/features/night_battle/nb_lobby_page.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/night_battle/nb_replay_page.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/features/night_battle/nb_session.dart';
import 'package:kampuslink/features/night_battle/nb_socket.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/render/compact_figure.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 13 Dec 2026, 18:00 Algiers; tonight's game at 20:30 Algiers.
final now = DateTime.utc(2026, 12, 13, 17);
final start = DateTime.utc(2026, 12, 13, 19, 30);

Map<String, dynamic> gameJson(String id, List<String> streams,
        {String subject = 'maths', bool bacNight = false, bool shared = false, DateTime? at}) =>
    {
      'id': id,
      'streams': streams,
      'subject': subject,
      'bac_night': bacNight,
      'shared': shared,
      'starts_at': (at ?? start).millisecondsSinceEpoch,
      'n': 15,
      'rounds': {'warmup': 5, 'bac': 6, 'final': 3, 'golden': 1},
      'replay_until': (at ?? start).add(const Duration(hours: 24)).millisecondsSinceEpoch,
    };

class FakeSocket implements NbSocket {
  final ctrl = StreamController<String>();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<String> get messages => ctrl.stream;

  @override
  void send(String text) => sent.add(jsonDecode(text) as Map<String, dynamic>);

  @override
  int? closeCode;

  @override
  Future<void> close() async {
    if (!ctrl.isClosed) await ctrl.close();
  }

  void push(Map<String, Object?> m) => ctrl.add(jsonEncode({'v': 1, ...m}));
}

Widget app(Widget child, {String lang = 'en'}) => MaterialApp(
  locale: Locale(lang),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  group('tonight', () {
    final today = NbDay.fromJson({
      'day': '2026-12-13',
      'games': [gameJson('nb-2026-12-13-se', ['se']), gameJson('nb-2026-12-13-m', ['m'], subject: 'physics')],
    });

    test('the student sees their stream game only', () {
      final t = decideTonight(now: now, stream: 'm', enabled: true, today: today);
      expect(t.status, NbStatus.game);
      expect(t.game!.id, 'nb-2026-12-13-m');
      expect(algiersTime(t.game!.startsAt), '20:30');
      expect(t.day, '2026-12-13');
    });

    test('the shared night is for every stream', () {
      final shared = NbDay.fromJson({
        'games': [gameJson('nb-2026-12-15-all', ['se', 'm', 'mtm'], subject: 'hg', shared: true)],
      });
      expect(decideTonight(now: now, stream: 'mtm', enabled: true, today: shared).game!.shared, isTrue);
    });

    test('switch off, offline, no game, Friday', () {
      expect(decideTonight(now: now, stream: 'se', enabled: false, today: today).status, NbStatus.off);
      expect(decideTonight(now: now, stream: 'se', enabled: true, today: null).status, NbStatus.offline);
      expect(decideTonight(now: now, stream: 'mtm', enabled: true, today: today).status, NbStatus.noGame);
      final friday = DateTime.utc(2026, 12, 18, 12);
      expect(
        decideTonight(now: friday, stream: 'se', enabled: true, today: const NbDay(day: '', games: [])).status,
        NbStatus.friday,
      );
    });

    test('yesterday is replayable after its end, until replay_until', () {
      final y = NbDay.fromJson({
        'games': [gameJson('nb-2026-12-12-se', ['se'], at: start.subtract(const Duration(days: 1)))],
      });
      final t = decideTonight(now: now, stream: 'se', enabled: true, today: today, yesterday: y);
      expect(t.replay!.id, 'nb-2026-12-12-se');
      final late = decideTonight(now: start.add(const Duration(hours: 1)), stream: 'se', enabled: true,
          today: today, yesterday: y);
      expect(late.replay, isNull);
    });

    test('the repository reads the CDN and keeps a copy for offline', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var online = true;
      final repo = NbRepository(
        prefs: prefs,
        token: () => 'tok',
        now: () => now,
        get: (url, h) async {
          if (!online) throw Exception('offline');
          final p = url.path;
          final body = p.endsWith('schedule.json')
              ? {'enabled': true}
              : p.endsWith('2026-12-13.json')
              ? {'day': '2026-12-13', 'games': [gameJson('nb-2026-12-13-se', ['se'])]}
              : null;
          return body == null ? http.Response('', 404) : http.Response(jsonEncode(body), 200);
        },
      );
      expect((await repo.tonight('se')).game!.id, 'nb-2026-12-13-se');
      online = false;
      expect((await repo.tonight('se')).game!.id, 'nb-2026-12-13-se');
    });
  });

  test('reminder choice: tonight and every night, kept on the phone', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    final n = c.read(nbReminderPrefsProvider.notifier);
    // Real dates: setTonight drops days older than 3 days, so a fixed date broke this test after 16 Dec.
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final today = day(DateTime.now());
    final tomorrow = day(DateTime.now().add(const Duration(days: 1)));
    await n.setTonight(today, true);
    expect(c.read(nbReminderPrefsProvider).remindOn(today), isTrue);
    expect(c.read(nbReminderPrefsProvider).remindOn(tomorrow), isFalse);
    await n.setEveryNight(true);
    expect(c.read(nbReminderPrefsProvider).remindOn(tomorrow), isTrue);
    expect(prefs.getBool(nbRemindEveryNightKey), isTrue);
    expect(prefs.getStringList(nbRemindTonightKey), [today]);
  });

  group('lobby', () {
    testWidgets('countdown, Bac Night label, reminder toggles', (t) async {
      final game = NbGame.fromJson(gameJson('nb-2026-12-17-se', ['se'], subject: 'mixed', bacNight: true));
      bool? tonight;
      await t.pumpWidget(app(FhemtFrame(
        child: Scaffold(
          body: NbLobbyView(
            tonight: NbTonight(status: NbStatus.game, game: game, day: '2026-12-13'),
            now: now,
            remind: const NbReminderPrefs(),
            onRemindTonight: (v) => tonight = v,
          ),
        ),
      )));
      expect(find.text('2:30:00'), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-bac-night')), findsOneWidget);
      expect(find.text('All subjects'), findsOneWidget);
      // the room is not open yet: no button, a note
      expect(find.text('Enter'), findsNothing);
      await t.tap(find.byKey(const ValueKey('nb-remind-tonight')));
      expect(tonight, isTrue);
    });

    testWidgets('Friday and offline states', (t) async {
      for (final (status, text) in [
        (NbStatus.friday, 'No Night Battle on Friday. See you Saturday at 20:30'),
        (NbStatus.offline, 'No connection. Night Battle needs the internet'),
      ]) {
        await t.pumpWidget(app(FhemtFrame(
          child: Scaffold(
            body: NbLobbyView(tonight: NbTonight(status: status), now: now, remind: const NbReminderPrefs()),
          ),
        )));
        expect(find.text(text), findsOneWidget);
      }
    });
  });

  group('game', () {
    late FakeSocket sock;
    late NbSession session;
    final server = DateTime.utc(2026, 12, 13, 19, 31).millisecondsSinceEpoch;

    Future<void> open(WidgetTester t, {String lang = 'en'}) async {
      sock = FakeSocket();
      session = NbSession(
        gameId: 'nb-2026-12-13-se',
        connect: (u) async {
          expect(u.toString(), contains('/live/nb-2026-12-13-se/ws?u=user-1234'));
          return sock;
        },
        token: () => 'tok',
        userId: 'user-1234',
        now: () => now,
      );
      await session.start();
      await t.pumpWidget(app(NbGameView(session: session, bacNight: true, onReport: () {}), lang: lang));
      sock.push({'t': 'hello', 'clock': server, 'starts': server - 60000, 'id': 'x', 'subject': 'maths', 'n': 15});
      await t.pump();
    }

    tearDown(() => session.dispose());

    testWidgets('joins with the token; lobby shows a count only when the server sends one', (t) async {
      await open(t);
      expect(sock.sent.first, {'t': 'join', 'token': 'tok', 'app_version': ''});
      sock.push({'t': 'lobby', 'n': null, 'starts': server + 60000});
      await t.pump();
      expect(find.text('Waiting for the start…'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      sock.push({'t': 'lobby', 'n': 120, 'starts': server + 60000});
      await t.pump();
      expect(find.text('120 players waiting'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('round cards: bac shows 📜, core never does', (t) async {
      await open(t);
      sock.push({'t': 'round', 'name': 'core', 'mult': 1});
      await t.pump();
      expect(find.text('Core round'), findsOneWidget);
      expect(find.textContaining('📜'), findsNothing);
      sock.push({'t': 'q', 'i': 5, 'n': 15, 'round': 'core', 'kind': 'concept', 'text': 'Core question',
          'opts': ['a', 'b', 'c', 'd'], 'read_ms': 3000, 'ans_ms': 15000, 't_open': server - 1000, 'bac': 2019});
      await t.pump();
      expect(find.byKey(const ValueKey('nb-bac-badge')), findsNothing);
      sock.push({'t': 'round', 'name': 'bac', 'mult': 1});
      await t.pump();
      expect(find.text('Bac round 📜'), findsOneWidget);
      sock.push({'t': 'q', 'i': 6, 'n': 15, 'round': 'bac', 'kind': 'concept', 'text': r'Find \(x\)',
          'opts': ['1', '2', '3', '4'], 'read_ms': 3000, 'ans_ms': 15000, 't_open': server - 1000, 'bac': 2019});
      await t.pump();
      expect(find.byKey(const ValueKey('nb-bac-badge')), findsOneWidget);
      expect(find.text('📜 Bac 2019'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('read time, answer, lock, reveal with %, ranks, results', (t) async {
      await open(t);
      sock.push({'t': 'q', 'i': 0, 'n': 15, 'round': 'warmup', 'kind': 'recall', 'text': 'First question',
          'opts': ['a', 'b', 'c', 'd'], 'read_ms': 3000, 'ans_ms': 10000, 't_open': server + 2000});
      await t.pump();
      expect(find.byKey(const ValueKey('nb-read')), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-opt-0')), findsNothing);
      // options open
      sock.push({'t': 'q', 'i': 0, 'n': 15, 'round': 'warmup', 'kind': 'recall', 'text': 'First question',
          'opts': ['a', 'b', 'c', 'd'], 'read_ms': 3000, 'ans_ms': 10000, 't_open': server - 2000, 'snap': 1});
      await t.pump();
      expect(find.text('8'), findsOneWidget); // seconds left on the ring
      await t.tap(find.byKey(const ValueKey('nb-opt-2')));
      await t.pump();
      expect(sock.sent.last, {'t': 'ans', 'i': 0, 'c': 2});
      expect(find.byKey(const ValueKey('nb-locked')), findsOneWidget);
      // a second tap is ignored
      await t.tap(find.byKey(const ValueKey('nb-opt-1')));
      expect(sock.sent.where((m) => m['t'] == 'ans').length, 1);
      sock.push({'t': 'reveal', 'i': 0, 'correct': 2, 'dist': [10, 5, 82, 3], 'right': 82, 'n': 340,
          'me': [1, 140, 140, 12, 3, 1, 50, 'swift_comet42', 10, 'calm_prism07', 2]});
      await t.pump();
      expect(find.text('82%'), findsOneWidget);
      expect(find.text('82% got it 💪'), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-points')), findsOneWidget);
      expect(find.text('incl. 50 speed bonus ⚡'), findsOneWidget);
      sock.push({'t': 'top', 'i': 0, 'top10': [
        {'n': 'swift_comet42', 'a': null, 's': 150},
        {'n': 'calm_prism07', 'a': null, 's': 148},
      ], 'n': 340, 't10': 120});
      await t.pump();
      await t.pump(const Duration(seconds: 2)); // the rank climbs from 15 to 12
      expect(find.text('You’re #12 of 340'), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-delta')), findsOneWidget);
      expect(find.text('10 points to pass \u2066swift_comet42\u2069'), findsOneWidget);
      expect(find.text('swift_comet42'), findsOneWidget);
      sock.push({'t': 'end', 'n': 340, 'podium': [
        {'r': 1, 'n': 'swift_comet42', 'a': null, 's': 1800},
      ], 'top50': [
        {'r': 1, 'n': 'swift_comet42', 'a': null, 's': 1800},
      ], 'wilayas': [{'w': 16, 'avg': 1200, 'n': 40}],
        'me': {'rank': 12, 'score': 1400, 'pct': 97, 'correct': 11, 'golden': true, 'league': 106,
            'rounds': {'warmup': 500, 'bac': 600, 'final': 0, 'golden': 300}}});
      await t.pump();
      await t.pump(const Duration(milliseconds: 100)); // one more frame for the results page
      expect(find.byKey(const ValueKey('nb-league')), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-bac-night-played')), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-bac-night-top10')), findsNothing);
      expect(find.text('You finished 12 of 340'), findsOneWidget);
      expect(find.text('Golden question ✓'), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-bac-night-badge')), findsOneWidget);
      await t.scrollUntilVisible(find.text('Alger'), 200, scrollable: find.byType(Scrollable).first);
      // wilaya battle: averages only, in its own section (never next to a username)
      final wilayaRow = find.ancestor(of: find.text('Alger'), matching: find.byType(Row)).first;
      expect(find.descendant(of: wilayaRow, matching: find.text('swift_comet42')), findsNothing);
      expect(find.byKey(const ValueKey('nb-report')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('no count under 50: just the rank; streak badge; figure from hello; 3 options', (t) async {
      await open(t);
      const svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 10 10'><rect width='10' height='10' fill='{{bg}}'/></svg>";
      sock.push({'t': 'hello', 'clock': server, 'starts': server - 60000, 'subject': 'maths', 'n': 15,
        'figs': [{'i': 3, 'fig': {'asset': {'svg': svg, 'height': 220, 'alt': {'en': 'a square'}}}}]});
      await t.pump();
      expect(session.figs.keys, [3]);
      sock.push({'t': 'q', 'i': 3, 'n': 15, 'round': 'warmup', 'kind': 'recall', 'text': 'Look at the figure',
          'opts': ['a', 'b', 'c'], 'read_ms': 3000, 'ans_ms': 15000, 't_open': server - 1000});
      await t.pump();
      expect(session.q!.fig, isNotNull);
      expect(find.byType(CompactFigure), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-opt-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-opt-3')), findsNothing);
      sock.push({'t': 'reveal', 'i': 3, 'correct': 1, 'dist': [20, 70, 10], 'right': 70, 'n': null,
          'me': [1, 120, 900, 4, 0, 3, 20, 'calm_prism07', 30, null, null]});
      sock.push({'t': 'top', 'i': 3, 'top10': [{'n': 'calm_prism07', 'a': null, 's': 930}], 'n': null, 't10': 0});
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      expect(find.text('You’re #4'), findsOneWidget);
      expect(find.byKey(const ValueKey('nb-streak')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a lost connection reconnects; replaced = stop', (t) async {
      final socks = [FakeSocket(), FakeSocket()];
      var k = 0;
      session = NbSession(
        gameId: 'g-1', connect: (u) async => socks[k++], token: () => 'tok', userId: 'user-1234', now: () => now);
      await session.start();
      await t.pumpWidget(app(NbGameView(session: session)));
      socks[0].push({'t': 'hello', 'clock': server, 'starts': server + 60000, 'n': 15});
      await t.pump();
      expect(session.stage, NbStage.lobby);
      await socks[0].close();
      await t.pump();
      expect(session.reconnecting, isTrue);
      expect(find.text('Connection lost, reconnecting…'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(socks[1].sent.first['t'], 'join');
      socks[1].closeCode = 4000;
      await socks[1].close();
      await t.pump();
      expect(session.stage, NbStage.error);
      expect(find.byKey(const ValueKey('nb-error')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('replay: always labelled, played locally', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final body = {
      'game_id': 'nb-2026-12-12-se', 'subject': 'maths', 'replay_until': start.millisecondsSinceEpoch,
      'questions': [
        {'i': 0, 'round': 'warmup', 'kind': 'recall', 'text': 'Q one', 'opts': ['a', 'b', 'c', 'd'], 'correct': 1,
          'sol': 'Because b.', 'bac': null, 'read_ms': 3000, 'ans_ms': 10000},
      ],
    };
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        nbGetProvider.overrideWithValue((u, h) async {
          expect(u.path, '/live/nb-2026-12-12-se/replay');
          return http.Response(jsonEncode(body), 200);
        }),
        nbRepositoryProvider.overrideWith((ref) => NbRepository(
            get: ref.watch(nbGetProvider), prefs: prefs, token: () => 'tok', now: () => now)),
      ],
      child: app(const NbReplayPage(gameId: 'nb-2026-12-12-se')),
    ));
    await t.pump();
    await t.pump();
    expect(find.text('Replay: yesterday’s Night Battle (not live, no ranking)'), findsOneWidget);
    expect(find.text('Warm-up'), findsOneWidget); // round card first
    await t.pump(const Duration(milliseconds: 1900));
    await t.pump(const Duration(milliseconds: 3100));
    await t.tap(find.byKey(const ValueKey('nb-replay-opt-0')));
    await t.pump();
    expect(find.text('Because b.'), findsOneWidget);
    expect(find.text('Replay: yesterday’s Night Battle (not live, no ranking)'), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('nb-replay-next')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('nb-replay-next')));
    await t.pump();
    expect(find.textContaining('Replay finished: 0/1 right'), findsOneWidget);
  });
}
