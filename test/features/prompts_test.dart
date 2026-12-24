import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show notifV2Provider;
import 'package:kampuslink/data/notif_v2/notif_prefs.dart';
import 'package:kampuslink/data/notif_v2/notif_push.dart' show notifTokenSyncProvider;
import 'package:kampuslink/data/prompts/prompts.dart';
import 'package:kampuslink/features/notif_v2/notif_ask.dart';
import 'package:kampuslink/features/prompts/happy_moment.dart';
import 'package:kampuslink/features/reminders/notif_permission.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Additions A + B of the hotfix (24 Dec 2026): the reminder sheet after a
/// win, the «Active les rappels» card, the Telegram sheet.

class _Perm implements NotifPermission {
  _Perm({this.on = false, this.answer = false});
  bool? on;
  bool answer;
  var asked = 0, settings = 0;
  @override
  Future<bool?> allowed() async => on;
  @override
  Future<bool> request() async {
    asked++;
    if (answer) on = true;
    return answer;
  }

  @override
  Future<void> openSettings() async => settings++;
}

/// The server of SQL 197 (its own rules are tested in 198).
class _Server {
  Map<String, dynamic>? telegram = {'ok': true, 'show': true, 'url': 'https://t.me/+test'};
  bool down = false;
  final calls = <String>[];
  Future<Map<String, dynamic>> rpc(String name, [Map<String, dynamic>? p]) async {
    if (down) throw StateError('offline');
    calls.add([name.substring(7), p!['p_kind'], ?p['p_answer']].join(' '));
    if (name == 'prompt_answer') return {'ok': true};
    return p['p_kind'] == 'telegram' ? telegram! : {'ok': true, 'show': true};
  }
}

void main() {
  late SharedPreferences prefs;
  late _Server server;
  var now = DateTime(2027, 1, 10, 12);

  Prompts prompts({bool offline = false}) =>
      Prompts(prefs, () => offline ? null : server.rpc, clock: () => now);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = _Server();
    now = DateTime(2027, 1, 10, 12);
    PromptSession.reset();
  });

  group('rules', () {
    test('notification sheet: 3 days apart, 5 times at most, also offline', () async {
      final p = prompts(offline: true);
      var shown = 0;
      for (var day = 0; day < 60; day++) {
        if ((await p.claim(PromptKind.notifSheet)).show) shown++;
        expect((await p.claim(PromptKind.notifSheet)).show, isFalse); // same day
        now = now.add(const Duration(days: 1));
        if (day == 1) expect(shown, 1);
        if (day == 3) expect(shown, 2);
      }
      expect(shown, 5);
    });

    test('Telegram: 14 days apart, 3 in a lifetime, never without the server', () async {
      expect((await prompts(offline: true).claim(PromptKind.telegram)).show, isFalse);
      server.down = true;
      expect((await prompts().claim(PromptKind.telegram)).show, isFalse);
      server.down = false;
      var shown = 0;
      for (var day = 0; day < 90; day++) {
        if ((await prompts().claim(PromptKind.telegram)).show) shown++;
        if (day == 13) expect(shown, 1);
        now = now.add(const Duration(days: 1));
      }
      expect(shown, 3);
    });

    test('Telegram: never again after joining; a new phone learns it from the server', () async {
      final p = prompts();
      await p.answer(PromptKind.telegram, true);
      now = now.add(const Duration(days: 100));
      expect((await p.claim(PromptKind.telegram)).show, isFalse);
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      server.telegram = {'ok': true, 'show': false, 'why': 'joined'};
      expect((await prompts().claim(PromptKind.telegram)).show, isFalse);
      server.calls.clear();
      expect((await prompts().claim(PromptKind.telegram)).show, isFalse);
      expect(server.calls, isEmpty); // remembered: no more calls
    });

    test('a strange link from the server is never shown', () async {
      server.telegram = {'ok': true, 'show': true, 'url': 'https://evil.example/x'};
      expect((await prompts().claim(PromptKind.telegram)).show, isFalse);
    });

    test('never the two sheets on the same day, in both directions', () async {
      final p = prompts();
      expect((await p.claim(PromptKind.notifSheet)).show, isTrue);
      expect((await p.claim(PromptKind.telegram)).show, isFalse);
      now = now.add(const Duration(days: 4));
      expect((await p.claim(PromptKind.telegram)).show, isTrue);
      expect((await p.claim(PromptKind.notifSheet)).show, isFalse);
    });

    test('card: stays that day, gone once closed, back 3 days later, 5 times', () async {
      final p = prompts(offline: true);
      var days = 0;
      for (var day = 0; day < 40; day++) {
        final first = (await p.claim(PromptKind.notifCard)).show;
        if (first) {
          days++;
          expect((await p.claim(PromptKind.notifCard)).show, isTrue); // still there
          await p.answer(PromptKind.notifCard, false);
          expect((await p.claim(PromptKind.notifCard)).show, isFalse); // closed
        }
        now = now.add(const Duration(days: 1));
      }
      expect(days, 5);
    });

    test('Android refuses: at once = blocked; two real refusals = blocked', () async {
      final p = prompts();
      expect(await requestNotifCounted(p, prefs, _Perm()), NotifRequest.blocked);
      expect(p.blocked, isTrue);
      expect(await requestNotifCounted(p, prefs, _Perm(answer: true)), NotifRequest.allowed);
      expect(p.blocked, isFalse);
      Future<NotifRequest> slow() => requestNotifCounted(p, prefs, _Perm(), instant: Duration.zero);
      expect(await slow(), NotifRequest.refused);
      expect(p.blocked, isFalse);
      expect(await slow(), NotifRequest.refused);
      expect(p.blocked, isTrue);
    });
  });

  group('screens', () {
    late _Perm perm;
    var tokens = 0;
    Widget app(Widget child, {String lang = 'fr', bool signedIn = true, List<Override> more = const []}) => ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isOnlineProvider.overrideWithValue(false),
        isSignedInProvider.overrideWithValue(signedIn),
        notifV2Provider.overrideWithValue(true),
        notifPermissionProvider.overrideWithValue(perm),
        promptsProvider.overrideWith((ref) => Prompts(prefs, () => server.rpc)),
        notifTokenSyncProvider.overrideWithValue(({bool force = false}) async {
          tokens++;
          return 'sent';
        }),
        ...more,
      ],
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: child),
      ),
    );
    Widget win({required bool happy}) => Consumer(
      builder: (context, ref, _) => TextButton(
        onPressed: () => maybePromptAfterWin(context, ref, happy: happy),
        child: const Text('win'),
      ),
    );
    Future<void> tapWin(WidgetTester t) async {
      await t.tap(find.text('win'));
      await t.pumpAndSettle();
    }

    final notif = find.byKey(const ValueKey('prompt-notif'));
    final telegram = find.byKey(const ValueKey('prompt-telegram'));

    setUp(() {
      perm = _Perm();
      tokens = 0;
    });

    testWidgets('first Daily 5: the exact words; Android asks only after Oui', (t) async {
      perm.answer = true;
      await t.pumpWidget(app(win(happy: false)));
      await t.pumpAndSettle();
      expect(notif, findsNothing); // never by itself
      await tapWin(t);
      expect(notif, findsOneWidget);
      expect(find.text('Tu veux un rappel demain à 18:30 ?'), findsOneWidget);
      expect(find.text('Plus tard'), findsOneWidget);
      expect(perm.asked, 0);
      await t.tap(find.text('Oui'));
      await t.pumpAndSettle();
      expect(perm.asked, 1);
      expect(tokens, 1); // the server learns the new permission
      final c = ProviderScope.containerOf(t.element(find.text('win')));
      expect(c.read(notifPrefsProvider).studyTime, '18:30');
      expect(server.calls, ['claim notif_sheet', 'answer notif_sheet accepted']);
      // the same session: no second sheet, also after a great score
      await tapWin(t);
      expect(notif, findsNothing);
      expect(telegram, findsNothing);
    });

    testWidgets('Plus tard: Android never asks; a low score never brings Telegram', (t) async {
      await t.pumpWidget(app(win(happy: false)));
      await tapWin(t);
      await t.tap(find.text('Plus tard'));
      await t.pumpAndSettle();
      expect(perm.asked, 0);
      expect(server.calls.last, 'answer notif_sheet refused');
      PromptSession.reset(); // another session, the same day
      await tapWin(t);
      expect(notif, findsNothing);
      expect(telegram, findsNothing);
    });

    testWidgets('Android will not ask any more: Oui opens the phone page, then the Home card', (t) async {
      await t.pumpWidget(app(Column(children: [win(happy: true), const NotifOffCard()])));
      await t.pumpAndSettle();
      final card = find.byKey(const ValueKey('notif-off-card'));
      expect(card, findsNothing); // not known as blocked yet
      await tapWin(t);
      await t.tap(find.text('Oui'));
      await t.pumpAndSettle();
      expect(perm.settings, 1);
      // back from the settings page, still off: the card
      Future<void> back() async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      }
      await back();
      expect(card, findsOneWidget);
      expect(find.text('Active les rappels'), findsOneWidget);
      await t.tap(find.text('Active les rappels'));
      expect(perm.settings, 2);
      perm.on = true; // the student turned them on
      await back();
      expect(card, findsNothing);
      expect(server.calls.last, 'answer notif_card accepted');
    });

    testWidgets('Telegram: allowed + a happy moment only; Rejoindre / Plus tard', (t) async {
      perm.on = true;
      await t.pumpWidget(app(win(happy: false)));
      await tapWin(t);
      expect(telegram, findsNothing);
      expect(server.calls, isEmpty);
      await t.pumpWidget(app(win(happy: true)));
      await tapWin(t);
      expect(telegram, findsOneWidget);
      expect(find.text('Rejoins la chaîne Fhemt sur Telegram'), findsOneWidget);
      expect(find.text('Rejoindre'), findsOneWidget);
      await t.tap(find.text('Plus tard'));
      await t.pumpAndSettle();
      expect(server.calls, ['claim telegram', 'answer telegram refused']);
    });

    testWidgets('signed out, or another sheet on top: nothing', (t) async {
      await t.pumpWidget(app(win(happy: true), signedIn: false));
      await tapWin(t);
      expect(notif, findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        app(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () {
                showModalBottomSheet<void>(context: context, builder: (_) => const Text('other sheet'));
                Future<void>.delayed(
                  const Duration(milliseconds: 50),
                  () => context.mounted ? maybePromptAfterWin(context, ref, happy: true) : null,
                );
              },
              child: const Text('win'),
            ),
          ),
        ),
      );
      await tapWin(t);
      expect(find.text('other sheet'), findsOneWidget);
      expect(notif, findsNothing);
      expect(server.calls, isEmpty); // nothing was counted
    });

    for (final lang in ['ar', 'fr', 'en']) {
      testWidgets('small phone, big letters, $lang: nothing overflows', (t) async {
        t.view.physicalSize = const Size(320, 480);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await prefs.setBool(Prompts.blockedKey, true);
        await t.pumpWidget(app(Column(children: [win(happy: true), const NotifOffCard()]), lang: lang));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('notif-off-card')), findsOneWidget);
        await tapWin(t); // blocked: the card, so the sheet is Telegram's
        expect(telegram, findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });
}
