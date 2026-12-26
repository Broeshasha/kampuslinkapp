// Study Desk (switch social_desk): the phone side. SQL 206 is tested in
// backend/sql/207_TEST_DESK.sql.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/social/desk.dart';
import 'package:kampuslink/data/social/notes.dart' show Reaction;
import 'package:kampuslink/features/profile/profile_page.dart' show shownAvatarProvider;
import 'package:kampuslink/features/social/desk_camera_page.dart';
import 'package:kampuslink/features/social/desk_circles.dart';
import 'package:kampuslink/features/social/desk_viewer_page.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'buddy_test.dart' show FakeSocial, key;
import 'notes_test.dart' as n;

Map<String, dynamic> snap(String id, {int hours = 2, String? subject = 'svt'}) => {
  'id': id,
  'subject': subject,
  'at': DateTime.utc(2027, 1, 14, 17 - hours).toIso8601String(),
  'expires': DateTime.utc(2027, 1, 15, 17 - hours).toIso8601String(),
  'my': null,
};

Map<String, dynamic> storiesJson({bool canPost = true, List<Map<String, dynamic>> mine = const []}) => {
  'ok': true,
  'can_post': canPost,
  'left_today': 4,
  'mine': mine,
  'stories': [
    {'u': 'amine_math', 'stream': 'math', 'tier': 'buddy', 'snaps': [snap('a1')]},
    {'u': 'sara_bac', 'stream': 'se', 'tier': 'stream', 'snaps': [snap('s1', hours: 5), snap('s2')]},
    {'u': 'nour_bac', 'stream': 'se', 'tier': 'stream', 'snaps': [snap('n1', subject: null)]},
    {'u': 'old_one', 'stream': 'se', 'tier': 'other', 'snaps': [snap('o1', hours: 25)]},
  ],
};

FakeSocial deskServer([Map<String, dynamic>? stories]) {
  final s = n.notesServer();
  s.answers['desk_stories'] = stories ?? storiesJson();
  s.answers['desk_begin'] = (Map<String, dynamic>? p) => <String, dynamic>{'ok': true, 'upload': p!['p_snap'], 'done': false};
  return s;
}

List<Override> overrides(FakeSocial s, {bool on = true, bool notes = true}) => [
  ...n.overrides(s, flags: Phase2Flags(socialDesk: on, socialNotes: notes, socialNotesPublic: notes)),
  shownAvatarProvider.overrideWithValue(3),
];

Future<GoRouter> pump(
  WidgetTester t,
  FakeSocial server, {
  String at = '/home',
  bool on = true,
  bool notes = true,
  String lang = 'fr',
  Size size = const Size(360, 800),
  double scale = 1,
  Widget home = const Scaffold(body: SafeArea(child: Column(children: [DeskCircles()]))),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(path: '/home', builder: (_, _) => home),
      GoRoute(path: '/desk', builder: (_, s) => DeskViewerPage(nickname: s.uri.queryParameters['u'])),
      GoRoute(path: '/desk/new', builder: (_, _) => const DeskCameraPage()),
      GoRoute(path: '/notes/new', builder: (_, _) => const Text('NOTE CAMERA')),
      GoRoute(path: '/u/:n', builder: (_, _) => const Text('STUDENT')),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: overrides(server, on: on, notes: notes),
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

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    n.prefs = await SharedPreferences.getInstance();
    n.tools = n.FakeTools();
    n.media = n.FakeMedia();
    n.picked = [];
  });

  test('unseen first inside a group, never across the groups', () {
    DeskStory s(String u, String tier) => DeskStory(
      nickname: u,
      tier: tier,
      snaps: [DeskSnap(id: u, at: DateTime(2027), expires: DateTime(2028))],
    );
    final all = [s('b1', 'buddy'), s('b2', 'buddy'), s('x1', 'other'), s('x2', 'other')];
    expect([for (final x in unseenFirst(all, {'b1', 'x1'})) x.nickname], ['b2', 'b1', 'x2', 'x1']);
    expect([for (final x in unseenFirst(all, {'b1', 'b2'})) x.nickname], ['b1', 'b2', 'x1', 'x2']);
  });

  testWidgets('switch off: nothing on Home, nothing asked', (t) async {
    final s = deskServer();
    await pump(t, s, on: false);
    expect(key('home-desks'), findsNothing);
    expect(s.of('desk_stories'), isEmpty);
  });

  testWidgets('Home: my desk first, then the groups; a photo of yesterday is not shown', (t) async {
    final s = deskServer();
    await pump(t, s);
    double x(String k) => t.getTopLeft(key(k)).dx;
    expect(x('desk-mine') < x('desk-amine_math'), isTrue);
    expect(x('desk-amine_math') < x('desk-sara_bac'), isTrue);
    expect(key('desk-old_one'), findsNothing);
    expect(s.of('desk_stories'), hasLength(1));
  });

  testWidgets('a guest with nothing to see has no empty row', (t) async {
    await pump(t, deskServer({'ok': true, 'can_post': false, 'left_today': 5, 'mine': <dynamic>[], 'stories': <dynamic>[]}));
    expect(key('home-desks'), findsNothing);
  });

  testWidgets('viewer: next, reactions, seen is kept on the phone', (t) async {
    final s = deskServer();
    await pump(t, s, at: '/home');
    await t.tap(key('desk-sara_bac'));
    await t.pumpAndSettle();
    expect(find.textContaining('disparaît dans 19 h'), findsOneWidget);
    expect(find.textContaining('En train de réviser'), findsOneWidget);
    await t.tap(key('desk-react-courage'));
    await t.pumpAndSettle();
    expect(s.of('react_item').single, {'p_kind': 'desk', 'p_item': 's1', 'p_reaction': 'courage'});
    await t.tap(key('desk-next'));
    await t.pumpAndSettle();
    expect(find.textContaining('disparaît dans 22 h'), findsOneWidget);
    await t.tap(key('desk-next'));
    await t.pumpAndSettle();
    expect(find.textContaining('nour_bac'), findsWidgets);
    expect(find.textContaining('En train de réviser'), findsNothing);
    await t.tap(key('desk-next'));
    await t.pumpAndSettle();
    expect(key('home-desks'), findsOneWidget); // the end: back on Home
    expect(n.prefs.getStringList('desk_seen_v1:u1')!.toSet(), {'s1', 's2', 'n1'});
  });

  testWidgets('report takes the photo away, block the whole student', (t) async {
    final s = deskServer();
    final r = await pump(t, s);
    await t.tap(key('desk-sara_bac'));
    await t.pumpAndSettle();
    await t.tap(key('desk-more'));
    await t.pumpAndSettle();
    await t.tap(key('note-report'));
    await t.pumpAndSettle();
    await t.tap(key('reason-face'));
    await t.pumpAndSettle();
    expect(s.of('report_item').single, {'p_kind': 'desk', 'p_item': 's1', 'p_reason': 'face'});
    expect(find.textContaining('disparaît dans 22 h'), findsOneWidget); // her second photo
    await t.tap(key('desk-more'));
    await t.pumpAndSettle();
    await t.tap(key('note-block'));
    await t.pumpAndSettle();
    await t.tap(key('ask-yes'));
    await t.pumpAndSettle();
    expect(s.of('block_user').single, {'p_user': 'sara_bac'});
    r.go('/home');
    await t.pumpAndSettle();
    expect(key('desk-sara_bac'), findsNothing);
    expect(key('desk-nour_bac'), findsOneWidget);
  });

  testWidgets('mine: numbers only, delete asks first', (t) async {
    final s = deskServer(storiesJson(mine: [{...snap('m1'), 'heart': 5, 'fire': 2, 'courage': 9, 'state': 'live'}]));
    await pump(t, s);
    await t.tap(key('desk-mine'));
    await t.pumpAndSettle();
    expect(find.text('9'), findsOneWidget);
    await t.tap(key('desk-more'));
    await t.pumpAndSettle();
    expect(s.of('desk_delete'), isEmpty);
    await t.tap(key('ask-yes'));
    await t.pumpAndSettle();
    expect(s.of('desk_delete').single, {'p_snap': 'm1'});
  });

  testWidgets('camera: no gallery, check, publish; a lost connection keeps the same id', (t) async {
    final s = deskServer();
    await pump(t, s);
    await t.tap(key('desk-add'));
    await t.pumpAndSettle();
    expect(key('camera-gallery'), findsNothing);
    expect(find.textContaining('arrière seulement'), findsOneWidget);
    await t.tap(key('camera-shutter'));
    await t.pumpAndSettle();
    n.media.failUploadsAfter = 0;
    await t.tap(key('desk-publish'));
    await t.pumpAndSettle();
    expect(find.text('Pas de connexion. Réessaie.'), findsOneWidget);
    n.media.failUploadsAfter = 9;
    await t.tap(key('desk-publish'));
    await t.pumpAndSettle();
    final ids = s.of('desk_begin').map((p) => p!['p_snap']).toSet();
    expect(ids, hasLength(1));
    expect(n.media.uploads, [ids.single]);
    expect(s.of('desk_publish'), hasLength(1));
    expect(key('home-desks'), findsOneWidget);
  });

  Future<void> post(WidgetTester t) async {
    await t.tap(key('desk-add'));
    await t.pumpAndSettle();
    await t.tap(key('camera-shutter'));
    await t.pumpAndSettle();
    await t.tap(key('desk-publish'));
    await t.pumpAndSettle();
  }

  testWidgets('refused by the server: back to the camera, nothing online', (t) async {
    final s = deskServer()
      ..answers['desk_publish'] = (Map<String, dynamic>? _) => <String, dynamic>{'ok': true, 'check': n.media.checks.isEmpty ? 'pending' : 'blocked'};
    await pump(t, s);
    await post(t);
    expect(n.media.checks, [s.of('desk_begin').single!['p_snap']]);
    expect(find.textContaining('ne peut pas être publiée'), findsOneWidget);
    expect(key('desk-publish'), findsNothing);
    expect(key('camera-shutter'), findsOneWidget);
  });

  testWidgets('no answer yet: «en vérification» on my circle; refused later = said once', (t) async {
    final s = deskServer({...storiesJson(), 'pending': 1, 'refused': 0})
      ..answers['desk_publish'] = <String, dynamic>{'ok': true, 'check': 'pending'};
    await pump(t, s);
    await post(t);
    expect(find.textContaining('est en vérification'), findsOneWidget);
    expect(find.text('En vérification'), findsOneWidget);
    s.answers['desk_stories'] = {...storiesJson(), 'pending': 0, 'refused': 1};
    await pump(t, s);
    expect(find.text('Non publiée'), findsOneWidget);
    await t.tap(key('desk-mine'));
    await t.pumpAndSettle();
    expect(find.textContaining('ne peut pas être publiée'), findsOneWidget);
    expect(find.text('Mon bureau'), findsOneWidget);
    await pump(t, s);
    expect(find.text('Non publiée'), findsNothing);
  });

  testWidgets('«Bureau | Note» only when both switches are on', (t) async {
    await pump(t, deskServer(), at: '/desk/new', notes: false);
    expect(key('mode-other'), findsNothing);
    await pump(t, deskServer(), at: '/desk/new');
    await t.tap(key('mode-other'));
    await t.pumpAndSettle();
    expect(find.text('NOTE CAMERA'), findsOneWidget);
  });

  testWidgets('small phone, big text, 3 languages: nothing overflows', (t) async {
    for (final lang in ['ar', 'fr', 'en']) {
      for (final at in ['/home', '/desk?u=sara_bac', '/desk/new']) {
        await pump(t, deskServer(), at: at, lang: lang, size: const Size(320, 640), scale: 1.3);
        expect(t.takeException(), isNull, reason: '$at $lang');
      }
      await t.tap(key('camera-shutter'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'check $lang');
    }
    expect(Reaction.values, hasLength(3));
  });
}
