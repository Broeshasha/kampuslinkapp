// Study Buddy (switch social_buddy): the phone side. SQL 200 is tested in
// backend/sql/201_TEST_BUDDY.sql.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/app/pending_link.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart';
import 'package:kampuslink/data/notif_v2/notif_push.dart' show isPushRoute;
import 'package:kampuslink/data/prompts/prompts.dart' show PromptSession;
import 'package:kampuslink/data/social/buddy.dart';
import 'package:kampuslink/data/social/social_api.dart';
import 'package:kampuslink/data/social/social_prefs.dart';
import 'package:kampuslink/features/challenge/challenge_share.dart';
import 'package:kampuslink/features/profile/profile_page.dart' show shownAvatarProvider;
import 'package:kampuslink/features/social/buddy_home_card.dart';
import 'package:kampuslink/features/social/buddy_pages.dart';
import 'package:kampuslink/features/social/buddy_profile_section.dart';
import 'package:kampuslink/features/social/social_alert_switches.dart';
import 'package:kampuslink/ui/fhemt/buddy_strings.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notif_v2_test.dart' show FakePlatform;

final now = DateTime.utc(2027, 1, 14, 17); // a Thursday, 18:00 in Algeria

Map<String, dynamic> buddyJson({
  String pair = 'p1',
  String nick = 'sara_bac',
  int flame = 14,
  int best = 21,
  bool studied = false,
  bool canNudge = false,
  bool nudged = false,
  bool both = false,
  bool tomorrow = false,
  bool checking = false,
}) => {
  'pair': pair,
  'nickname': nick,
  'stream': 'se',
  'flame': flame,
  'best': best,
  'checking': checking,
  'starts_tomorrow': tomorrow,
  'buddy_studied': studied,
  'both_today': both,
  'rest_used': true,
  'can_nudge': canNudge,
  'nudged': nudged,
  'week': ['both', 'both', 'rest', both ? 'both' : 'today', '', '', ''],
};

Map<String, dynamic> listJson({
  bool me = true,
  List<Map<String, dynamic>> buddies = const [],
  List<Map<String, dynamic>> moments = const [],
  List<Map<String, dynamic>> codes = const [],
  String today = '2027-01-14',
}) => {
  'ok': true,
  'today': today,
  'me_studied': me,
  'buddies': buddies,
  'moments': moments,
  'codes': codes,
  'codes_left': 3 - codes.length,
};

/// The server: answers per function; every call is kept.
class FakeSocial {
  FakeSocial([Map<String, dynamic>? list]) : answers = {'buddy_list': list ?? listJson()};
  final Map<String, dynamic> answers;
  final calls = <(String, Map<String, dynamic>?)>[];
  bool online = true;

  Future<Map<String, dynamic>> call(String name, [Map<String, dynamic>? p]) async {
    calls.add((name, p));
    if (!online) throw Exception('no network');
    final a = answers[name];
    if (a is Map<String, dynamic> Function(Map<String, dynamic>?)) return a(p);
    return a is Map<String, dynamic>
        ? jsonDecode(jsonEncode(a)) as Map<String, dynamic>
        : {'ok': true};
  }

  Iterable<Map<String, dynamic>?> of(String name) => calls.where((c) => c.$1 == name).map((c) => c.$2);
}

class _Auth extends AuthController {
  @override
  AuthView build() => const AuthView.user('u1');
}

class _Streak extends StreakController {
  @override
  Future<StreakInfo?> build() async => null;
}

late SharedPreferences prefs;
late FakePlatform platform;
final shared = <String>[];

List<Override> overrides(FakeSocial server, {bool on = true, bool guest = false, bool flags = true}) => [
  sharedPrefsProvider.overrideWithValue(prefs),
  authControllerProvider.overrideWith(_Auth.new),
  isGuestProvider.overrideWithValue(guest),
  if (flags) phase2FlagsProvider.overrideWithValue(Phase2Flags(socialBuddy: on)),
  socialRpcProvider.overrideWithValue(server.call),
  socialNowProvider.overrideWithValue(() => now),
  streakProvider.overrideWith(_Streak.new),
  shownAvatarProvider.overrideWithValue(3),
  notifPlatformProvider.overrideWithValue(platform),
  challengeShareProvider.overrideWithValue((text, _) async => shared.add(text)),
];

Future<GoRouter> pump(
  WidgetTester t,
  FakeSocial server, {
  Widget home = const Scaffold(body: BuddyHomeCard()),
  String at = '/home',
  bool on = true,
  bool guest = false,
  String lang = 'fr',
  Size size = const Size(360, 800),
  double scale = 1,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(path: '/home', builder: (_, _) => home),
      GoRoute(path: '/daily5', builder: (_, _) => const Text('DAILY5')),
      GoRoute(path: '/buddies', builder: (_, s) => BuddyPage(pair: s.uri.queryParameters['p'])),
      GoRoute(path: '/b/:code', builder: (_, s) => BuddyJoinPage(code: s.pathParameters['code']!)),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: overrides(server, on: on, guest: guest),
      child: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: MaterialApp.router(
          theme: FhemtTheme.light(),
          locale: Locale(lang),
          supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          routerConfig: router,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return router;
}

Finder key(String k) => find.byKey(ValueKey(k));

void main() {
  setUp(() async {
    PromptSession.reset();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    platform = FakePlatform();
    shared.clear();
  });

  test('flags: all social switches are off unless the server says so', () {
    for (final c in [null, <String, dynamic>{}, {'social_buddy': false}]) {
      final f = Phase2Flags.fromConfig(c, 'u1');
      expect(
        [f.socialBuddy, f.socialNotes, f.socialNotesPublic, f.socialDesk, f.socialFollow, f.showFollowerCount],
        everyElement(isFalse),
      );
    }
    expect(Phase2Flags.fromConfig({'social_buddy': [fingerprint('u1')]}, 'u1').socialBuddy, isTrue);
    expect(Phase2Flags.fromConfig({'social_buddy': [fingerprint('u1')]}, 'u2').socialBuddy, isFalse);
  });

  test('codes and links', () {
    for (final ok in ['7K2QXY', 'fh-7k2qxy', 'FH 7K2 QXY', ' 7k2qxy ']) {
      expect(cleanBuddyCode(ok), '7K2QXY');
    }
    for (final bad in ['', '7K2Q', 'FH-7K2QX', '7K2QXO', '7K2QX1', 'سسسسسس']) {
      expect(cleanBuddyCode(bad), isNull, reason: bad);
    }
    expect(cleanBuddyCode('FHFHAB'), 'FHFHAB'); // a code may itself start with FH
    expect(buddyLink('FH-7K2QXY'), 'https://kampus-link.com/b/7K2QXY');
    expect(isBuddyLink('/b/7K2QXY'), isTrue);
    expect(isBuddyLink('/b/../home'), isFalse);
    expect(linkFromReferrer('buddy=7k2qxy'), '/b/7K2QXY');
    expect(linkFromReferrer('challenge=abcd23'), '/c/ABCD23');
    expect(isPushRoute('/buddies'), isTrue);
    expect(isPushRoute('/b/7K2QXY'), isFalse);
    pendingLink.value = '/b/7K2QXY';
    expect(takePendingLink(), '/b/7K2QXY');
  });

  test('the social channel is NOT one of the 5: nothing new on phones by default', () {
    expect(notifChannels.length, 5);
    expect(notifChannels.map((c) => c.id), isNot(contains(socialNotifChannel.id)));
  });

  group('off = the app as before', () {
    for (final (name, on, guest) in [('switch off', false, false), ('guest', true, true)]) {
      testWidgets(name, (t) async {
        final server = FakeSocial(listJson(buddies: [buddyJson()]));
        await pump(
          t,
          server,
          on: on,
          guest: guest,
          home: const Scaffold(
            body: Column(children: [BuddyHomeCard(), BuddyProfileSection(), SocialAlertSwitches()]),
          ),
        );
        expect(find.byType(Text), findsNothing);
        expect(find.byType(ListTile), findsNothing);
        expect(server.calls, isEmpty); // not one request
      });
    }
  });

  group('Home card', () {
    testWidgets('no buddy: one quiet card, closed for good', (t) async {
      final server = FakeSocial();
      await pump(t, server);
      expect(key('home-buddy-invite'), findsOneWidget);
      await t.tap(key('home-buddy-hide'));
      await t.pumpAndSettle();
      expect(key('home-buddy-invite'), findsNothing);
      await pump(t, server);
      expect(key('home-buddy-invite'), findsNothing);
    });

    testWidgets('the one I can cheer on is first; one tap sends one nudge', (t) async {
      final server = FakeSocial(
        listJson(buddies: [buddyJson(flame: 30, studied: true, both: true), buddyJson(pair: 'p2', nick: 'amine_math', flame: 6, canNudge: true)]),
      );
      server.answers['buddy_nudge'] = <String, dynamic>{'ok': true};
      await pump(t, server);
      expect(find.textContaining('amine_math'), findsWidgets);
      expect(find.text('+1'), findsOneWidget);
      server.answers['buddy_list'] = listJson(buddies: [buddyJson(pair: 'p2', nick: 'amine_math', flame: 6, nudged: true)]);
      await t.tap(key('home-buddy-cheer'));
      await t.pumpAndSettle();
      expect(server.of('buddy_nudge').single, {'p_pair': 'p2'});
      expect(t.widget<OutlinedButton>(key('home-buddy-cheer')).onPressed, isNull);
      expect(find.text('Encouragement envoyé'), findsOneWidget);
    });

    testWidgets('a moment is shown once, then told to the server; one per visit', (t) async {
      final server = FakeSocial(
        listJson(
          buddies: [buddyJson(flame: 7, both: true, studied: true)],
          moments: [
            {'type': 'milestone', 'pair': 'p1', 'nickname': 'sara_bac', 'n': 7, 'flame': 7},
            {'type': 'kept', 'pair': 'p2', 'nickname': 'amine_math', 'flame': 3},
            {'type': 'something_new', 'pair': 'p3', 'nickname': 'x'},
          ],
        ),
      );
      await pump(t, server);
      expect(key('buddy-moment-milestone'), findsOneWidget);
      expect(find.text('Une semaine ensemble'), findsOneWidget);
      expect(find.textContaining('14 jours'), findsOneWidget);
      Navigator.of(t.element(key('buddy-moment-milestone'))).pop();
      await t.pumpAndSettle();
      expect(server.of('buddy_seen').single, {'p_pair': 'p1', 'p_type': 'milestone', 'p_n': 7});
      expect(PromptSession.usedAt(DateTime.now()), isTrue); // no reminder / Telegram sheet after it
    });

    testWidgets('another automatic sheet this session: the moment waits, it is not lost', (t) async {
      PromptSession.use(DateTime.now());
      final server = FakeSocial(
        listJson(
          buddies: [buddyJson(flame: 7, both: true, studied: true)],
          moments: [
            {'type': 'milestone', 'pair': 'p1', 'nickname': 'sara_bac', 'n': 7, 'flame': 7},
          ],
        ),
      );
      await pump(t, server);
      expect(key('home-buddy'), findsOneWidget);
      expect(key('buddy-moment-milestone'), findsNothing);
      expect(server.of('buddy_seen'), isEmpty);
    });

    testWidgets('yesterday from the cache is not shown as today', (t) async {
      await prefs.setString(
        buddyCacheKey('u1'),
        jsonEncode(listJson(today: '2027-01-13', buddies: [buddyJson(studied: true)])),
      );
      final server = FakeSocial()..online = false;
      await pump(t, server);
      expect(key('home-buddy'), findsNothing);
      await prefs.setString(
        buddyCacheKey('u1'),
        jsonEncode(
          listJson(
            buddies: [buddyJson(studied: true)],
            moments: [
              {'type': 'kept', 'pair': 'p1', 'nickname': 'sara_bac', 'flame': 14},
            ],
          ),
        ),
      );
      await pump(t, server);
      expect(key('home-buddy'), findsOneWidget); // same day: shown offline
      expect(key('buddy-moment-kept'), findsNothing); // moments only from the server
    });
  });

  test('refresh: at most one call in 2 minutes, unless forced', () async {
    final server = FakeSocial();
    final c = ProviderContainer(overrides: overrides(server));
    addTearDown(c.dispose);
    c.listen(buddyProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await c.read(buddyProvider.notifier).refresh();
    await c.read(buddyProvider.notifier).refresh();
    expect(server.of('buddy_list').length, 1);
    await c.read(buddyProvider.notifier).refresh(force: true);
    expect(server.of('buddy_list').length, 2);
  });

  group('invite and accept', () {
    testWidgets('make a code, share it with the link', (t) async {
      final server = FakeSocial();
      server.answers['buddy_create_invite'] = (Map<String, dynamic>? _) {
        server.answers['buddy_list'] = listJson(
          codes: [
            {'code': 'FH-7K2QXY', 'expires_at': '2027-01-16T17:00:00Z'},
          ],
        );
        return <String, dynamic>{'ok': true, 'code': 'FH-7K2QXY'};
      };
      await pump(t, server);
      await t.tap(key('home-buddy-invite'));
      await t.pumpAndSettle();
      expect(server.of('buddy_create_invite'), isEmpty); // nothing made by just looking
      await t.tap(key('buddy-make-code'));
      await t.pumpAndSettle();
      expect(find.text('FH-7K2QXY'), findsOneWidget);
      await t.tap(key('buddy-send'));
      await t.pumpAndSettle();
      expect(shared.single, contains('https://kampus-link.com/b/7K2QXY'));
      expect(shared.single, contains('FH-7K2QXY'));
    });

    testWidgets('a wrong code stays on the sheet; a good one opens the accept screen', (t) async {
      final server = FakeSocial();
      server.answers['buddy_preview'] = <String, dynamic>{'ok': true, 'code': 'FH-7K2QXY', 'nickname': 'sara_bac', 'stream': 'se'};
      server.answers['buddy_accept'] = (Map<String, dynamic>? _) {
        server.answers['buddy_list'] = listJson(buddies: [buddyJson(flame: 0, best: 0, tomorrow: true)]);
        return <String, dynamic>{'ok': true, 'pair': 'p1'};
      };
      server.answers['get_social_prefs'] = <String, dynamic>{'ok': true, 'asked': false};
      server.answers['set_social_prefs'] = <String, dynamic>{'ok': true, 'asked': true, 'buddy_nudge': true, 'buddy_reminder': true};
      await pump(t, server);
      await t.tap(key('home-buddy-invite'));
      await t.pumpAndSettle();
      await t.tap(key('buddy-have-code'));
      await t.pumpAndSettle();
      await t.enterText(key('buddy-code-field'), 'FH-12');
      await t.tap(key('buddy-code-next'));
      await t.pumpAndSettle();
      expect(key('buddy-error'), findsOneWidget);
      expect(server.of('buddy_preview'), isEmpty); // no try wasted on a typo
      await t.enterText(key('buddy-code-field'), 'fh-7k2qxy');
      await t.tap(key('buddy-code-next'));
      await t.pumpAndSettle();
      expect(find.textContaining('sara_bac'), findsWidgets);
      expect(find.textContaining('Promo bac 2027'), findsOneWidget);
      await t.dragUntilVisible(find.textContaining('pas de chat'), find.byType(ListView), const Offset(0, -80));
      expect(server.of('buddy_accept'), isEmpty);
      await t.tap(key('buddy-accept'));
      await t.pumpAndSettle();
      expect(server.of('buddy_accept').single, {'p_code': '7K2QXY'});
      // the one question about alerts: nothing on before a yes
      expect(server.of('set_social_prefs'), isEmpty);
      expect(platform.log.where((x) => x.contains('social_v3')), isEmpty);
      await t.tap(key('buddy-alerts-yes'));
      await t.pumpAndSettle();
      expect(server.of('set_social_prefs').single, {
        'p': {'buddy_nudge': true, 'buddy_reminder': true},
      });
      expect(platform.log.where((x) => x.contains('social_v3')), isNotEmpty);
      expect(find.textContaining('commence demain'), findsWidgets);
    });

    for (final e in ['bad_code', 'own_code', 'already', 'full_me', 'full_them', 'too_many_tries', 'offline']) {
      testWidgets('accept screen: $e in calm words', (t) async {
        final server = FakeSocial();
        server.answers['buddy_preview'] = <String, dynamic>{'ok': false, 'error': e};
        await pump(t, server, at: '/b/7K2QXY');
        expect(key('buddy-join-error'), findsOneWidget);
        expect(find.text(const BuddyStrings('fr').error(e)), findsOneWidget);
        expect(key('buddy-accept'), findsNothing);
      });
    }
  });

  group('page', () {
    testWidgets('leave asks first; no = nothing', (t) async {
      final server = FakeSocial(listJson(buddies: [buddyJson(canNudge: true)]));
      server.answers['get_social_prefs'] = <String, dynamic>{'ok': true, 'asked': true};
      await pump(t, server, at: '/buddies');
      await t.tap(key('buddy-leave'));
      await t.pumpAndSettle();
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(server.of('buddy_leave'), isEmpty);
      await t.tap(key('buddy-leave'));
      await t.pumpAndSettle();
      server.answers['buddy_list'] = listJson();
      await t.tap(key('social-ask-yes'));
      await t.pumpAndSettle();
      expect(server.of('buddy_leave').single, {'p_pair': 'p1'});
      expect(find.text('Pas encore de buddy'), findsOneWidget);
    });

    testWidgets('not studied yet: the button opens the Daily 5, never a nudge', (t) async {
      final server = FakeSocial(listJson(me: false, buddies: [buddyJson(studied: true)]));
      server.answers['get_social_prefs'] = <String, dynamic>{'ok': true, 'asked': true};
      await pump(t, server, at: '/buddies');
      await t.tap(key('buddy-main'));
      await t.pumpAndSettle();
      expect(find.text('DAILY5'), findsOneWidget);
      expect(server.of('buddy_nudge'), isEmpty);
    });

    for (final lang in ['ar', 'fr', 'en']) {
      testWidgets('small phone, big text, $lang: nothing overflows', (t) async {
        final server = FakeSocial(
          listJson(
            buddies: [
              buddyJson(nick: 'a_very_long_username_12', canNudge: true),
              buddyJson(pair: 'p2', nick: 'amine_math'),
              buddyJson(pair: 'p3', nick: 'nour_phys'),
            ],
          ),
        );
        server.answers['get_social_prefs'] = <String, dynamic>{'ok': true, 'asked': true};
        server.answers['buddy_preview'] = <String, dynamic>{'ok': true, 'nickname': 'a_very_long_username_12', 'stream': 'mtm'};
        for (final at in ['/buddies', '/b/7K2QXY', '/home']) {
          await pump(t, server, at: at, lang: lang, size: const Size(320, 600), scale: 1.3);
          expect(t.takeException(), isNull, reason: '$at $lang');
        }
      });
    }
  });

  group('alert switches', () {
    test('a change made offline waits, then goes out; nothing is lost', () async {
      final server = FakeSocial()..online = false;
      server.answers['set_social_prefs'] = (Map<String, dynamic>? p) => <String, dynamic>{
        'ok': true,
        'asked': true,
        ...(p!['p'] as Map).cast<String, dynamic>(),
      };
      final c = ProviderContainer(overrides: overrides(server));
      addTearDown(c.dispose);
      final ctl = c.read(socialPrefsProvider.notifier);
      expect(c.read(socialPrefsProvider).on, isEmpty);
      await ctl.set({'buddy_nudge': true});
      expect(c.read(socialPrefsProvider).get('buddy_nudge'), isTrue);
      expect(ctl.hasPending, isTrue);
      server.online = true;
      await ctl.refresh();
      expect(ctl.hasPending, isFalse);
      expect(server.of('set_social_prefs').last, {
        'p': {'buddy_nudge': true},
      });
      expect(c.read(socialPrefsProvider).on, {'buddy_nudge'});
    });
  });

  test('no blame, fear or countdown in the words', () {
    for (final lang in ['fr', 'en']) {
      final s = BuddyStrings(lang);
      final all = [s.brokenBody(9), s.newFlame, s.leaveBody, s.cheerHint, s.askBody, s.studyFirst, ...s.rules].join(' ').toLowerCase();
      for (final w in ['perdu', 'éteinte', 'faute', 'lost', 'fault', 'jours avant', 'days left']) {
        expect(all, isNot(contains(w)));
      }
    }
  });
}
