// Google Play in-app review (+22, switch review_prompt_on): when it may be
// called, and every "never".
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/challenge/challenge_repository.dart' show Challenge;
import 'package:kampuslink/data/prompts/play_review.dart';
import 'package:kampuslink/data/prompts/prompts.dart';
import 'package:kampuslink/features/profile/share_app.dart';
import 'package:kampuslink/features/prompts/play_review_moment.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Play implements PlayReviewApi {
  bool there = true;
  bool broken = false;
  int asked = 0;
  @override
  Future<bool> available() async => there;
  @override
  Future<void> request() async {
    asked++;
    if (broken) throw StateError('no Play');
  }
}

void main() {
  late SharedPreferences prefs;
  late _Play play;
  late List<String> calls;
  Map<String, dynamic> Function() answer = () => {'ok': true, 'show': true};
  var on = true, online = true;
  var now = DateTime(2027, 1, 10, 12);

  PlayReview review() => PlayReview(
    prefs: prefs,
    api: play,
    rpc: () => online
        ? (name, [p]) async {
            calls.add('$name ${p ?? ''}'.trim());
            return name == 'review_claim' ? answer() : {'ok': true};
          }
        : null,
    on: () => on,
    build: () async => 22,
    clock: () => now,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({'review_first_win_at': '2026-12-01T10:00:00.000'});
    prefs = await SharedPreferences.getInstance();
    play = _Play();
    calls = [];
    answer = () => {'ok': true, 'show': true};
    on = online = true;
    now = DateTime(2027, 1, 10, 12);
    PromptSession.reset();
    PlayReview.resetSession();
  });

  group('rules', () {
    test('the server says yes: Google is called, then counted; not again that day', () async {
      await review().sessionDone();
      await review().sessionDone();
      expect(await review().ask(() => true), isTrue);
      expect(calls, ['review_claim {p_build: 22, p_sessions: 2}', 'prompt_answer {p_kind: review, p_answer: accepted}']);
      PromptSession.reset();
      expect(await review().ask(() => true), isFalse);
      expect(play.asked, 1);
      // and no other prompt of ours that day
      final p = Prompts(prefs, () => null, clock: () => now);
      for (final k in PromptKind.values) {
        expect(p.localOk(k), isFalse, reason: k.id);
      }
      now = now.add(const Duration(days: 1));
      expect(Prompts(prefs, () => null, clock: () => now).localOk(PromptKind.notifSheet), isTrue);
    });

    test('switch off, offline, no Play: no server call at all', () async {
      on = false;
      expect(await review().ask(() => true), isFalse);
      on = true;
      online = false;
      expect(await review().ask(() => true), isFalse);
      online = true;
      play.there = false;
      expect(await review().ask(() => true), isFalse);
      expect((calls, play.asked), (isEmpty, 0));
    });

    test('the server says no, or fails: silent, no retry the same day', () async {
      for (final a in <Map<String, dynamic> Function()>[
        () => {'ok': true, 'show': false, 'why': 'days'},
        () => {'ok': false, 'error': 'bad_answer'},
        () => throw StateError('PGRST202'),
      ]) {
        answer = a;
        calls.clear();
        expect(await review().ask(() => true), isFalse);
        expect(await review().ask(() => true), isFalse);
        expect(calls.length, 1);
        now = now.add(const Duration(days: 1));
      }
      expect(play.asked, 0);
      // a "no" does not use up the day of the other prompts
      expect(Prompts(prefs, () => null, clock: () => now).localOk(PromptKind.notifSheet), isTrue);
    });

    test('Google fails: swallowed', () async {
      play.broken = true;
      expect(await review().ask(() => true), isFalse);
      expect(calls.length, 1); // not counted as asked
    });

    test('never in the session of the first win', () async {
      await prefs.clear();
      expect(await review().ask(() => true), isFalse);
      now = now.add(const Duration(hours: 1));
      expect(await review().ask(() => true), isFalse);
      expect(calls, isEmpty);
      PlayReview.resetSession(); // the app was closed and opened again
      expect(await review().ask(() => true), isTrue);
    });

    test('never on a day with another prompt, also after a restart', () async {
      for (final k in PromptKind.values) {
        await prefs.setString(Prompts.dayKey(k), '2027-01-10');
        expect(review().mayAsk(), isFalse, reason: k.id);
        await prefs.remove(Prompts.dayKey(k));
      }
      expect(review().mayAsk(), isTrue);
      PromptSession.use(now); // buddy, reminder... sheets
      await Future<void>.delayed(Duration.zero);
      expect(review().mayAsk(), isFalse);
      PromptSession.reset();
      expect(review().mayAsk(), isFalse);
      now = now.add(const Duration(days: 1));
      expect(review().mayAsk(), isTrue);
      PromptSession.noteShown(now); // the rules of the public parts, the technology option
      await Future<void>.delayed(Duration.zero);
      expect(review().mayAsk(), isFalse);
    });

    test('left the result screen: not claimed', () async {
      expect(await review().ask(() => false), isFalse);
      expect((calls, play.asked), (isEmpty, 0));
    });

    test('a win', () {
      expect([goodScore(7, 10), goodScore(6, 10), goodScore(0, 0)], [true, false, false]);
      Challenge c(List<Map<String, Object?>> r) => Challenge({'results': r});
      expect(c([{'me': true, 'score': 5}, {'score': 4}]).won, isTrue);
      expect(c([{'me': true, 'score': 5}, {'score': 5}]).won, isFalse);
      expect(c([{'me': true, 'score': 5}]).won, isFalse); // nobody else yet
      expect(c([{'score': 5}]).won, isFalse);
    });
  });

  group('on screen', () {
    Widget app(Widget child) => ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        playReviewProvider.overrideWith((ref) => review()),
        openStorePageProvider.overrideWithValue((uri) async {
          calls.add('$uri');
          return true;
        }),
      ],
      child: MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: child),
      ),
    );
    Widget result() => Consumer(
      builder: (context, ref, _) => TextButton(onPressed: () => maybeAskReview(context, ref), child: const Text('win')),
    );

    testWidgets('after a calm moment, with no words of ours', (t) async {
      await t.pumpWidget(app(result()));
      await t.tap(find.text('win'));
      await t.pump(const Duration(milliseconds: 1400));
      expect((calls, play.asked), (isEmpty, 0));
      await t.pump(const Duration(milliseconds: 200));
      await t.pump();
      expect(play.asked, 1);
      expect(find.byType(Text), findsOneWidget);
    });

    testWidgets('a sheet, a dialog, another page, or the screen left: nothing', (t) async {
      for (final open in <void Function(BuildContext)>[
        (c) => showModalBottomSheet<void>(context: c, builder: (_) => const Text('x')).ignore(),
        (c) => showDialog<void>(context: c, builder: (_) => const Text('x')).ignore(),
        (c) => Navigator.of(c).push(MaterialPageRoute<void>(builder: (_) => const Text('x'))).ignore(),
      ]) {
        await t.pumpWidget(app(result()));
        await t.tap(find.text('win'));
        open(t.element(find.text('win')));
        await t.pump(const Duration(seconds: 2));
        await t.pump();
        expect((calls, play.asked), (isEmpty, 0));
        await t.pumpWidget(const SizedBox());
      }
      await t.pumpWidget(app(result()));
      await t.tap(find.text('win'));
      await t.pumpWidget(app(const Text('Home')));
      await t.pump(const Duration(seconds: 2));
      expect((calls, play.asked), (isEmpty, 0));
    });

    testWidgets('the settings row opens the Play page, never the rating sheet', (t) async {
      on = false; // always there
      await t.pumpWidget(app(const RateOnPlayTile()));
      await t.tap(find.text('Noter Fhemt sur Google Play'));
      await t.pump();
      expect(calls, ['review_link_tap', 'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink']);
      expect(play.asked, 0);
    });
  });
}
