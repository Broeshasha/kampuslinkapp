// Study Notes + Following (switches social_notes, social_follow): the phone
// side. SQL 204 is tested in backend/sql/205_TEST_NOTES.sql, the photo Worker
// in backend/workers/kl-media/test.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/social/buddy.dart' show socialNowProvider;
import 'package:kampuslink/data/social/media_client.dart';
import 'package:kampuslink/data/social/note_draft.dart';
import 'package:kampuslink/data/social/notes.dart';
import 'package:kampuslink/data/social/post_rules.dart';
import 'package:kampuslink/data/social/photo_prep.dart';
import 'package:kampuslink/data/social/social_api.dart';
import 'package:kampuslink/features/social/founder_reports_page.dart';
import 'package:kampuslink/features/social/note_camera_page.dart';
import 'package:kampuslink/features/social/note_check_page.dart';
import 'package:kampuslink/features/social/note_gallery.dart';
import 'package:kampuslink/features/social/notes_feed.dart';
import 'package:kampuslink/features/social/notes_pages.dart';
import 'package:kampuslink/features/social/notes_widgets.dart' show NotePhoto;
import 'package:kampuslink/features/social/post_rules_page.dart';
import 'package:kampuslink/features/social/social_alert_switches.dart' show socialAlertKeysProvider;
import 'package:kampuslink/features/social/photo_camera.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'buddy_test.dart' show FakeSocial, key, now;
export 'buddy_test.dart' show key;

/// A sheet of paper with lines (SAMPLE), as a JPEG.
Uint8List samplePage({int w = 480, int h = 640, int tint = 0, bool exif = false}) {
  final i = img.Image(width: w, height: h);
  img.fill(i, color: img.ColorRgb8(250 - tint * 6, 247, 236 - tint * 4));
  for (var y = h ~/ 8; y < h - 40; y += h ~/ 16) {
    img.drawLine(i, x1: w ~/ 10, y1: y, x2: w - w ~/ 10 - (y * 7) % (w ~/ 3), y2: y, color: img.ColorRgb8(40, 60, 150), thickness: 3);
  }
  if (exif) {
    i.exif.imageIfd['Make'] = 'SecretPhone';
    i.exif.gpsIfd['GPSLatitude'] = 36;
  }
  return img.encodeJpg(i, quality: 80);
}

class FakeTools implements PhotoTools {
  bool broken = false;
  final removed = <String>[];
  Uint8List Function(int side) make = (side) => samplePage(w: side * 3 ~/ 4, h: side, exif: true);

  @override
  Future<Uint8List?> shrink(String path, int side, int quality) async => broken ? null : make(side == maxPhotoSide ? 640 : 160);
  @override
  Future<String> tempFile(Uint8List bytes) async => 'temp.jpg';
  @override
  Future<void> remove(String path) async => removed.add(path);
}

/// kl-media: the same bytes in and out as backend/workers/kl-media/worker.js.
class FakeMedia {
  final reads = <List<dynamic>>[];
  final uploads = <String>[], checks = <String>[];
  bool checkOffline = false;
  final refused = <String>{};
  int failUploadsAfter = 999;
  int first401 = 0;
  final pages = <int, Uint8List>{};

  Future<(int, Uint8List)> post(Uri url, Map<String, String> h, Uint8List body) async {
    if (first401 > 0) {
      first401--;
      return (401, Uint8List(0));
    }
    if (url.path.startsWith('/v1/page/')) {
      if (uploads.length >= failUploadsAfter) throw const SocketException('offline');
      final n = ByteData.sublistView(body).getUint32(0);
      final full = body.sublist(4, 4 + n), thumb = body.sublist(4 + n);
      expect([full[0], full[1], thumb[0], thumb[1]], [0xff, 0xd8, 0xff, 0xd8]);
      uploads.add(url.pathSegments.last);
      return (200, Uint8List.fromList(utf8.encode('{"ok":true}')));
    }
    if (url.path.startsWith('/v1/check/')) {
      checks.add(url.pathSegments.last);
      if (checkOffline) throw const SocketException('offline');
      return (200, Uint8List.fromList(utf8.encode('{"ok":true}')));
    }
    final items = (jsonDecode(utf8.decode(body)) as Map)['items'] as List;
    reads.add(items);
    final blobs = [
      for (final i in items)
        if (refused.contains(i['id'])) Uint8List(0) else pages[i['p'] as int] ??= samplePage(tint: i['p'] as int),
    ];
    final head = utf8.encode(jsonEncode([for (final b in blobs) b.length]));
    final out = BytesBuilder()..add((ByteData(4)..setUint32(0, head.length)).buffer.asUint8List());
    out.add(head);
    blobs.forEach(out.add);
    return (200, out.takeBytes());
  }
}

class FakeCamera implements PhotoCamera {
  FakeCamera({this.works = true});
  final bool works;
  static int shots = 0;
  @override
  Future<bool> open() async => works;
  @override
  Widget preview() => const ColoredBox(color: Color(0xFF3A3D45)); // the camera picture
  @override
  Future<String> shoot() async => 'shot${shots++}.jpg';
  @override
  Future<void> close() async {}
}

Map<String, dynamic> noteJson(int i, {bool mine = false, bool public = true, String? u, int pages = 3, String state = 'ok'}) => {
  'id': '00000000-0000-4000-8000-00000000000$i',
  'u': u ?? (mine ? 'moi_bac' : 'sara_bac'),
  'stream': 'se',
  'subject': 'svt',
  'chapter': 'Les enzymes',
  'chapter_no': 3,
  'pages': pages,
  'at': '2027-01-14T15:00:00Z',
  'public': public,
  'state': state,
  'mine': mine,
  'following': false,
  'sizes': [for (var p = 0; p < pages; p++) [480, 640]],
  'heart': 24,
  'fire': 11,
  'courage': 6,
  'my': null,
};

FakeSocial notesServer() {
  final s = FakeSocial();
  s.answers.addAll({
    'feed_notes': (Map<String, dynamic>? p) => p?['p_cursor'] == null
        ? <String, dynamic>{'ok': true, 'notes': [for (var i = 1; i < 5; i++) noteJson(i)], 'next': {'t': 'x'}}
        : <String, dynamic>{'ok': true, 'notes': [noteJson(4), noteJson(5, u: 'amine_math')], 'next': null},
    'notes_home': <String, dynamic>{
      'ok': true,
      'folders': [
        {'subject': 'svt', 'n': 48},
        {'subject': 'maths', 'n': 63},
        {'subject': 'physics', 'n': 37},
      ],
    },
    'notes_folders': <String, dynamic>{
      'ok': true,
      'total': 23,
      'folders': [
        {'subject': 'svt', 'n': 9, 'private': 3},
        {'subject': 'maths', 'n': 7, 'private': 0},
        {'subject': 'physics', 'n': 5, 'private': 0},
        {'subject': 'philosophy', 'n': 2, 'private': 2},
      ],
    },
    'notes_folder': <String, dynamic>{
      'ok': true,
      'notes': [noteJson(1, mine: true), noteJson(2, mine: true, public: false), noteJson(3, mine: true, pages: 1)],
    },
    'note_open': <String, dynamic>{'ok': true, 'note': noteJson(1)},
    'profile_public': <String, dynamic>{
      'ok': true, 'u': 'sara_bac', 'stream': 'se', 'mine': false, 'streak': 18, 'lessons': 46, 'notes': 23,
      'following': false, 'can_follow': true,
      'folders': [
        {'subject': 'svt', 'n': 9},
        {'subject': 'maths', 'n': 7},
      ],
    },
    'admin_reports_list': <String, dynamic>{
      'ok': true,
      'items': [
        {
          'kind': 'note', 'id': noteJson(1)['id'], 'state': 'hidden', 'reports': 3,
          'reasons': ['face', 'name'], 'u': 'sara_bac', 'pages': 3, 'removed_before': 1,
        },
      ],
    },
    'admin_report_resolve': <String, dynamic>{'ok': true},
    'report_user': <String, dynamic>{'ok': true},
    'social_terms': <String, dynamic>{'ok': true, 'version': 3, 'accepted': false},
    'social_terms_accept': <String, dynamic>{'ok': true, 'version': 3, 'accepted': true},
    'admin_user_reports_list': <String, dynamic>{'ok': true, 'users': []},
    'note_begin': (Map<String, dynamic>? p) => <String, dynamic>{
      'ok': true,
      'note': p!['p_note'],
      'uploads': [
        for (var i = 0; i < (p['p_pages'] as List).length; i++) {'id': 'up$i', 'position': i + 1, 'done': false},
      ],
    },
  });
  return s;
}

class _Auth extends AuthController {
  @override
  AuthView build() => const AuthView.user('u1');
}

late SharedPreferences prefs;
late FakeTools tools;
late FakeMedia media;
List<String> picked = [];

List<Override> overrides(FakeSocial server, {bool on = true, bool public = true, bool follow = true, bool guest = false, Phase2Flags? flags}) => [
  sharedPrefsProvider.overrideWithValue(prefs),
  authControllerProvider.overrideWith(_Auth.new),
  isGuestProvider.overrideWithValue(guest),
  phase2FlagsProvider.overrideWithValue(flags ?? Phase2Flags(socialNotes: on, socialNotesPublic: public, socialFollow: follow)),
  socialRpcProvider.overrideWithValue(server.call),
  socialNowProvider.overrideWithValue(() => now),
  photoToolsProvider.overrideWithValue(tools),
  photoCameraProvider.overrideWithValue(FakeCamera.new),
  noteGalleryProvider.overrideWithValue((max) async => picked.take(max).toList()),
  noteSubjectsProvider.overrideWithValue(const [FSubject.svt, FSubject.maths, FSubject.physics, FSubject.general]),
  noteChaptersProvider.overrideWith((ref, s) async => const []),
  mediaClientProvider.overrideWithValue(
    MediaClient(
      baseUrl: () => 'https://media.test',
      token: () => 'old',
      freshToken: () async => 'new',
      post: media.post,
      cacheDir: () async => null,
    ),
  ),
  myNicknameProvider.overrideWithValue('moi_bac'),
];

Future<GoRouter> pump(
  WidgetTester t,
  FakeSocial server, {
  Widget home = const Scaffold(body: SizedBox()),
  String at = '/home',
  bool on = true,
  bool public = true,
  bool follow = true,
  bool guest = false,
  String lang = 'fr',
  Size size = const Size(360, 800),
  double scale = 1,
  ThemeData? theme,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final router = GoRouter(
    initialLocation: at,
    routes: [
      GoRoute(path: '/home', builder: (_, _) => home),
      GoRoute(path: '/reels-tab', builder: (_, _) => const Scaffold(body: ReelsNotesTab())),
      GoRoute(path: '/notes/new', builder: (_, _) => const NoteCameraPage()),
      GoRoute(path: '/notes/check', builder: (_, _) => const NoteCheckPage()),
      GoRoute(path: '/notes/mine', builder: (_, _) => const MyNotesPage()),
      GoRoute(
        path: '/notes/folder/:s',
        builder: (_, s) => NotesFolderPage(
          subject: FSubject.parse(s.pathParameters['s']),
          user: s.uri.queryParameters['u'],
          filter: s.uri.queryParameters['f'] ?? 'all',
        ),
      ),
      GoRoute(path: '/notes/n/:id', builder: (_, s) => NoteViewPage(id: s.pathParameters['id']!)),
      GoRoute(path: '/u/:name', builder: (_, s) => StudentPublicPage(nickname: s.pathParameters['name']!)),
      GoRoute(path: '/reports', builder: (_, _) => const FounderReportsPage()),
    ],
  );
  addTearDown(router.dispose);
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: overrides(server, on: on, public: public, follow: follow, guest: guest),
      child: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale), disableAnimations: true),
        child: MaterialApp.router(
          theme: theme ?? FhemtTheme.light(),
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
    prefs = await SharedPreferences.getInstance();
    tools = FakeTools();
    media = FakeMedia();
    picked = [];
  });

  group('photo checks', () {
    test('every information block leaves the JPEG, the picture stays', () {
      final raw = samplePage(exif: true);
      expect(latin1.decode(raw), contains('SecretPhone'));
      final clean = stripJpeg(raw)!;
      expect(latin1.decode(clean), isNot(contains('SecretPhone')));
      expect(latin1.decode(clean), isNot(contains('Exif')));
      expect(jpegSize(clean), (480, 640));
      expect(img.decodeJpg(clean)!.getPixel(5, 5).r, img.decodeJpg(raw)!.getPixel(5, 5).r);
      // hidden bytes after the end of the picture go too
      expect(stripJpeg(Uint8List.fromList([...raw, ...latin1.encode('HIDDEN')])), clean);
      expect(stripJpeg(Uint8List(500)), isNull);
    });

    test('a broken file is refused; the temporary file goes', () async {
      final prep = PhotoPrep(tools);
      expect((await prep.prepare('a')).width, 480);
      expect(tools.removed, ['temp.jpg']);
      tools.broken = true;
      await expectLater(prep.prepare('a'), throwsA(isA<PhotoRefused>().having((e) => e.why, 'why', 'broken')));
    });
  });

  group('photo client', () {
    MediaClient client({Directory? dir}) => MediaClient(
      baseUrl: () => 'https://media.test',
      token: () => 'old',
      freshToken: () async => 'new',
      post: media.post,
      cacheDir: () async => dir,
      maxCacheBytes: 30000,
    );

    test('10 small photos = 1 request; asked twice = still 1', () async {
      final c = client();
      final refs = [for (var i = 0; i < 10; i++) PhotoRef('n$i', 1, thumb: true)];
      final a = c.loadMany(refs), b = c.load(refs[3]);
      expect((await a).every((x) => x != null), isTrue);
      expect(await b, isNotNull);
      await c.loadMany(refs);
      expect(media.reads, hasLength(1));
      await c.loadMany([for (var i = 20; i < 32; i++) PhotoRef('n$i', 1)]);
      expect([for (final r in media.reads) r.length], [10, 10, 2]);
    });

    test('kept on the phone, trimmed, and forgotten with the note', () async {
      final dir = Directory.systemTemp.createTempSync('fhemt_media');
      addTearDown(() => dir.deleteSync(recursive: true));
      final c = client(dir: dir);
      await c.load(const PhotoRef('a', 1));
      await c.load(const PhotoRef('b', 1));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(dir.listSync(), hasLength(2));
      await client(dir: dir).load(const PhotoRef('a', 1));
      expect(media.reads, hasLength(2)); // the third came from the disk
      await c.forget('a');
      expect(dir.listSync(), hasLength(1));
      for (var i = 0; i < 6; i++) {
        File('${dir.path}/x$i').writeAsBytesSync(Uint8List(10000));
      }
      await c.trim();
      expect(dir.listSync().whereType<File>().fold(0, (s, f) => s + f.lengthSync()), lessThanOrEqualTo(30000));
    });

    test('refused = null; an old login is renewed once', () async {
      media
        ..refused.add('no')
        ..first401 = 1;
      expect(await client().load(const PhotoRef('no', 1)), isNull);
      expect(media.reads, hasLength(1));
      media.first401 = 2;
      expect(await client().load(const PhotoRef('yes', 1)), isNull);
    });
  });

  group('a new note', () {
    ProviderContainer box(FakeSocial s) {
      final c = ProviderContainer(overrides: overrides(s));
      addTearDown(c.dispose);
      return c;
    }

    test('nothing is chosen the first time; then the last choice', () {
      final c = box(notesServer());
      expect(c.read(noteDraftProvider).public, isNull);
      c.read(noteDraftProvider.notifier).setSubject(FSubject.svt);
      expect(c.read(noteDraftProvider).canShoot, isFalse);
      c.read(noteDraftProvider.notifier).setPublic(false);
      expect(c.read(noteDraftProvider).canShoot, isTrue);
      expect(box(notesServer()).read(noteDraftProvider).public, isFalse);
    });

    test('at most 10 pages; the camera files are deleted', () async {
      final c = box(notesServer());
      final d = c.read(noteDraftProvider.notifier);
      expect(await d.add([for (var i = 0; i < 12; i++) 'f$i']), ['full']);
      expect(c.read(noteDraftProvider).pages, hasLength(10));
      expect(tools.removed, containsAll(['f0', 'f9']));
    });

    test('a lost connection goes on with the same note; a change makes a new one', () async {
      final s = notesServer();
      final c = box(s);
      final d = c.read(noteDraftProvider.notifier)..setSubject(FSubject.svt);
      await d.add(['a', 'b', 'c']);
      media.failUploadsAfter = 1;
      expect((await d.send(public: true)).error, 'offline');
      expect(c.read(noteDraftProvider).busy, isFalse);
      s.answers['note_publish'] = (Map<String, dynamic>? _) =>
          media.uploads.length < 3 ? <String, dynamic>{'ok': false, 'error': 'pages_missing'} : <String, dynamic>{'ok': true};
      media.failUploadsAfter = 999;
      final first = s.of('note_begin').first!['p_note'];
      expect((await d.send(public: true)).ok, isTrue);
      expect(s.of('note_begin').last!['p_note'], first);
      expect(s.of('note_begin').last!.keys, isNot(contains('p_checked')));
      expect(c.read(noteDraftProvider).pages, isEmpty);

      await d.add(['a']);
      media.failUploadsAfter = 0;
      await d.send(public: true);
      await d.send(public: false);
      final ids = s.of('note_begin').map((p) => p!['p_note']).toList();
      expect(ids[ids.length - 1], isNot(ids[ids.length - 2]));
    });

    /// The server: «pending» until [checks] asked the photo check, then [after].
    FakeSocial checking(String after, {int? page}) => notesServer()
      ..answers['note_publish'] = (Map<String, dynamic>? _) => <String, dynamic>{
        'ok': true, 'public': media.checks.isNotEmpty && after == 'clean',
        'check': media.checks.isEmpty || media.checkOffline ? 'pending' : after, 'page': page,
      };

    test('public: the server checks the photos, then says clean / blocked; no answer = still pending', () async {
      for (final (after, offline, want) in [('clean', false, 'clean'), ('blocked', false, 'blocked'), ('clean', true, 'pending')]) {
        media = FakeMedia()..checkOffline = offline;
        final s = checking(after, page: after == 'blocked' ? 2 : null);
        final c = box(s);
        final d = c.read(noteDraftProvider.notifier)..setSubject(FSubject.svt);
        await d.add(['a', 'b']);
        final a = await d.send(public: true);
        expect((a.ok, a.check, a.badPage), (true, want, after == 'blocked' ? 2 : null));
        expect(media.checks, [s.of('note_begin').single!['p_note']]);
        // refused: the pages stay, to take the bad one out
        expect(c.read(noteDraftProvider).pages, hasLength(want == 'blocked' ? 2 : 0));
      }
    });

    test('private: the photos are never sent to the check', () async {
      final s = notesServer()..answers['note_publish'] = <String, dynamic>{'ok': true, 'public': false, 'check': 'none', 'page': null};
      final d = box(s).read(noteDraftProvider.notifier)..setSubject(FSubject.svt);
      await d.add(['a']);
      expect((await d.send(public: false)).ok, isTrue);
      expect(media.checks, isEmpty);
    });

    test('refused, then changed: the private copy is deleted and a new note is made', () async {
      final s = checking('blocked', page: 1);
      final d = box(s).read(noteDraftProvider.notifier)..setSubject(FSubject.svt);
      await d.add(['a']);
      await d.send(public: true);
      final first = s.of('note_begin').single!['p_note'];
      await d.dropBlocked();
      expect(s.of('note_delete').single, {'p_note': first});
      await d.send(public: true);
      expect(s.of('note_begin').last!['p_note'], isNot(first));
    });
  });

  test('feed: 10 at a time, no double, reaction shown at once and taken back', () async {
    final s = notesServer();
    final c = ProviderContainer(overrides: overrides(s));
    addTearDown(c.dispose);
    final feed = c.read(notesFeedProvider.notifier);
    await feed.more();
    expect(c.read(notesFeedProvider).notes, hasLength(4));
    await Future<void>.delayed(Duration.zero);
    expect(media.reads, hasLength(1)); // the thumbnails: one request
    await feed.more();
    expect(c.read(notesFeedProvider).notes, hasLength(5));
    expect(c.read(notesFeedProvider).done, isTrue);
    await feed.more();
    expect(s.of('feed_notes'), hasLength(2));

    final act = c.read(noteActionsProvider);
    final n = c.read(notesFeedProvider).notes.first;
    await act.react(n, Reaction.fire);
    expect(c.read(notesFeedProvider).notes.first.counts[Reaction.fire], 12);
    await act.react(c.read(notesFeedProvider).notes.first, Reaction.heart);
    expect(c.read(notesFeedProvider).notes.first.counts, {Reaction.heart: 25, Reaction.fire: 11, Reaction.courage: 6});
    s.answers['react_item'] = <String, dynamic>{'ok': false, 'error': 'not_found'};
    await act.react(c.read(notesFeedProvider).notes.first, null);
    expect(c.read(notesFeedProvider).notes.first.my, Reaction.heart);
    expect(c.read(notesFeedProvider).notes.first.counts[Reaction.heart], 25);

    await act.block('sara_bac');
    expect([for (final x in c.read(notesFeedProvider).notes) x.nickname], ['amine_math']);
  });

  testWidgets('camera: no photo before Public or Private is chosen', (t) async {
    final r = await pump(t, notesServer(), at: '/notes/new');
    expect(find.text('Choisis Publique ou Privée pour continuer'), findsOneWidget);
    await t.tap(key('camera-shutter'));
    await t.pumpAndSettle();
    expect(key('camera-next'), findsNothing);
    await t.tap(key('choice-private'));
    await t.pumpAndSettle();
    expect(key('camera-choose'), findsNothing);
    await t.tap(key('camera-shutter'));
    await t.pumpAndSettle();
    expect(find.text('1/10'), findsOneWidget);
    picked = ['g1', 'g2'];
    await t.tap(key('camera-gallery'));
    await t.pumpAndSettle();
    expect(find.text('3/10'), findsOneWidget);
    tools.broken = true;
    await t.tap(key('camera-shutter'));
    await t.pumpAndSettle();
    expect(find.text("Impossible d'ouvrir cette photo."), findsOneWidget);
    expect(find.text('3/10'), findsOneWidget);
    await t.tap(key('camera-next'));
    await t.pumpAndSettle();
    expect(find.text('Vérifie ta note'), findsOneWidget);
    expect(r.canPop(), isTrue);
  });

  Future<void> toCheck(WidgetTester t, FakeSocial s, {String lang = 'fr', List<String> photos = const ['a', 'b'], Size size = const Size(360, 800), double scale = 1}) async {
    await pump(t, s, at: '/notes/new', lang: lang, size: size, scale: scale);
    await t.tap(key('choice-public'));
    await t.pumpAndSettle();
    picked = photos;
    await t.tap(key('camera-gallery'));
    await t.pumpAndSettle();
    await t.tap(key('camera-next'));
    await t.pumpAndSettle();
  }

  Map<String, dynamic> refusedAnswer(int page) => {'ok': true, 'public': false, 'check': 'blocked', 'page': page};

  testWidgets('refused by the server: which page, keep it private or change it', (t) async {
    final s = notesServer()..answers['note_publish'] = refusedAnswer(2);
    await toCheck(t, s);
    await t.tap(key('check-publish'));
    await t.pumpAndSettle();
    expect(find.text('La photo de la page 2 ne peut pas être publiée. Garde la note en privé ?'), findsOneWidget);
    await t.tap(find.text('Modifier'));
    await t.pumpAndSettle();
    expect(find.byType(NoteCheckPage), findsOneWidget);
    expect(s.of('note_delete'), hasLength(1));
    await t.tap(key('check-remove')); // it already shows page 2
    await t.pumpAndSettle();
    expect(find.textContaining('1 page sur 10'), findsOneWidget);
    await t.tap(key('check-publish'));
    await t.pumpAndSettle();
    expect(find.text('Cette photo ne peut pas être publiée. Garde-la en privé ?'), findsOneWidget);
    await t.tap(key('ask-yes'));
    await t.pumpAndSettle();
    expect(find.byType(MyNotesPage), findsOneWidget);
    expect(find.text('Gardée dans Ma bibliothèque'), findsOneWidget);
    expect(s.of('note_delete'), hasLength(1));
  });

  testWidgets('no answer yet: «en vérification», never «publié»', (t) async {
    final s = notesServer()..answers['note_publish'] = <String, dynamic>{'ok': true, 'public': false, 'check': 'pending', 'page': null};
    await toCheck(t, s);
    await t.tap(key('check-publish'));
    await t.pumpAndSettle();
    expect(find.textContaining('En vérification'), findsOneWidget);
    expect(find.text("C'est publié"), findsNothing);
  });

  testWidgets('my library: a note in check can be taken back, a refused one cannot be made public', (t) async {
    final s = notesServer()
      ..answers['notes_folder'] = <String, dynamic>{
        'ok': true,
        'notes': [
          {...noteJson(1, mine: true, public: false), 'check': 'pending'},
          {...noteJson(2, mine: true, public: false), 'check': 'blocked', 'bad_page': 3},
          {...noteJson(3, mine: true, public: false), 'check': 'none'},
        ],
      };
    await pump(t, s, at: '/notes/folder/svt');
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
    Finder note(int i) => find.ancestor(of: find.byType(NotePhoto).at(i - 1), matching: find.byType(InkWell)).first;
    await t.longPress(note(1));
    await t.pumpAndSettle();
    expect(find.text('Rendre privée'), findsOneWidget);
    await t.tap(key('change-public'));
    await t.pumpAndSettle();
    expect(s.of('note_set_public').single!['p_public'], isFalse);
    await t.longPress(note(2));
    await t.pumpAndSettle();
    expect(find.text('La photo de la page 3 ne peut pas être publiée. La note reste privée.'), findsOneWidget);
    expect(key('change-public'), findsNothing);
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    // private -> public: checked at that moment
    s.answers['note_set_public'] = <String, dynamic>{'ok': true, 'public': false, 'check': 'pending', 'page': null};
    s.answers['note_publish'] = refusedAnswer(1);
    await t.longPress(note(3));
    await t.pumpAndSettle();
    await t.tap(key('change-public'));
    await t.pumpAndSettle();
    expect(media.checks, [noteJson(3)['id']]);
    expect(find.text('La photo de la page 1 ne peut pas être publiée. La note reste privée.'), findsOneWidget);
  });

  testWidgets('the refusal fits a small phone, big text, 3 languages', (t) async {
    for (final lang in ['ar', 'fr', 'en']) {
      await prefs.clear();
      await toCheck(t, notesServer()..answers['note_publish'] = refusedAnswer(2), lang: lang, size: const Size(320, 640), scale: 1.3);
      expect(t.takeException(), isNull, reason: '$lang before');
      await t.tap(key('check-publish'));
      await t.pumpAndSettle();
      expect(key('ask-yes'), findsOneWidget);
      expect(t.takeException(), isNull, reason: lang);
    }
  });

  testWidgets('publish: pages sent, then my library', (t) async {
    final s = notesServer();
    await pump(t, s, at: '/notes/new');
    await t.tap(key('choice-public'));
    await t.pumpAndSettle();
    picked = ['a', 'b'];
    await t.tap(key('camera-gallery'));
    await t.pumpAndSettle();
    await t.tap(key('camera-next'));
    await t.pumpAndSettle();
    await t.tap(key('check-publish'));
    await t.pumpAndSettle();
    expect(media.uploads, ['up0', 'up1']);
    expect(s.of('note_publish'), isNotEmpty);
    expect(find.byType(MyNotesPage), findsOneWidget);
  });

  testWidgets('Reels tab: the switch shows the notes; reactions, follow, report', (t) async {
    final s = notesServer();
    await pump(t, s, home: const Scaffold(body: NotesFeedView()));
    expect(find.text('sara_bac', findRichText: true).evaluate().length + find.textContaining('sara_bac').evaluate().length, greaterThan(0));
    expect(find.text("Note d'élève · pas corrigée par Fhemt"), findsOneWidget);
    await t.tap(key('react-heart'));
    await t.pumpAndSettle();
    expect(find.text('25'), findsOneWidget);
    await t.tap(key('follow-sara_bac'));
    await t.pumpAndSettle();
    expect(s.of('follow_user').single, {'p_user': 'sara_bac', 'p_on': true});
    await t.tap(key('note-more'));
    await t.pumpAndSettle();
    await t.tap(key('note-report'));
    await t.pumpAndSettle();
    await t.tap(key('reason-name'));
    await t.pumpAndSettle();
    expect(s.of('report_item').single!['p_reason'], 'name');
    // the other pages are asked only when the student goes there
    expect(media.reads.expand((r) => r).where((i) => (i as Map)['s'] == 'f'), isEmpty);
  });

  group('rules before the first photo', () {
    const home = PostRulesGate(child: Text('CAMERA'));

    testWidgets('once, in 3 languages, small phone; the server writes the yes down', (t) async {
      for (final lang in ['ar', 'fr', 'en']) {
        await prefs.clear();
        final s = notesServer();
        await pump(t, s, home: home, lang: lang, size: const Size(320, 568), scale: 1.5);
        expect(find.text('CAMERA'), findsNothing);
        expect(t.getRect(key('rules-yes')).bottom, lessThanOrEqualTo(568)); // in sight without scrolling
        await t.scrollUntilVisible(key('rules-terms'), 200, scrollable: find.byType(Scrollable).first);
        await t.tap(key('rules-yes'));
        await t.pumpAndSettle();
        expect(s.of('social_terms_accept').single, {'p_version': 3});
        expect(find.text('CAMERA'), findsOneWidget);
        final again = notesServer();
        await pump(t, again, home: home, lang: lang);
        expect(find.text('CAMERA'), findsOneWidget);
        expect(again.of('social_terms'), isEmpty);
      }
    });

    testWidgets('accepted on another phone = no page', (t) async {
      final s = notesServer()..answers['social_terms'] = <String, dynamic>{'ok': true, 'version': 3, 'accepted': true};
      await pump(t, s, home: home);
      expect(find.text('CAMERA'), findsOneWidget);
      expect(s.of('social_terms_accept'), isEmpty);
    });

    testWidgets('offline: a clear line, no camera, and it works later', (t) async {
      final s = notesServer()..online = false;
      await pump(t, s, home: home);
      await t.tap(key('rules-yes'));
      await t.pumpAndSettle();
      expect(find.text('CAMERA'), findsNothing);
      expect(key('rules-error'), findsOneWidget);
      s.online = true;
      await t.tap(key('rules-yes'));
      await t.pumpAndSettle();
      expect(find.text('CAMERA'), findsOneWidget);
    });

    test('the server says "terms": the page comes back', () async {
      await prefs.setBool(postRulesKey('u1'), true);
      final s = notesServer()..answers['note_set_public'] = <String, dynamic>{'ok': false, 'error': 'terms'};
      final c = ProviderContainer(overrides: overrides(s));
      addTearDown(c.dispose);
      expect(c.read(postRulesProvider), isTrue);
      final a = await c.read(noteActionsProvider).setPublic(Note.fromJson(noteJson(1)), true);
      expect(a.error, 'terms');
      expect(c.read(postRulesProvider), isFalse);
    });

    test('both cameras are behind the page, everywhere in the router', () {
      final router = File('lib/app/router.dart').readAsStringSync();
      expect(RegExp(r'PostRulesGate\(child: (Note|Desk)CameraPage\(\)\)').allMatches(router), hasLength(2));
      expect(RegExp(r'(Note|Desk)CameraPage\(\)').allMatches(router), hasLength(2));
    });
  });

  testWidgets('report the student, not the photo: the note stays, the reason goes with the nickname', (t) async {
    final s = notesServer();
    await pump(t, s, home: const Scaffold(body: NotesFeedView()));
    await t.tap(key('note-more'));
    await t.pumpAndSettle();
    await t.tap(key('student-report'));
    await t.pumpAndSettle();
    expect(key('reason-face'), findsNothing);
    await t.tap(key('reason-insult'));
    await t.pumpAndSettle();
    expect(s.of('report_user').single, {'p_user': 'sara_bac', 'p_reason': 'insult'});
    expect(s.of('report_item'), isEmpty);
    expect(key('note-more'), findsWidgets);
  });

  testWidgets('switches: no «Suivre» without social_follow or for a guest', (t) async {
    await pump(t, notesServer(), home: const Scaffold(body: NotesFeedView()), follow: false);
    expect(key('follow-sara_bac'), findsNothing);
    expect(key('feed-following'), findsNothing);
    await pump(t, notesServer(), home: const Scaffold(body: NotesFeedView()), guest: true);
    expect(key('follow-sara_bac'), findsNothing);
    final off = notesServer();
    await pump(
      t,
      off,
      on: false,
      home: const Scaffold(body: Column(children: [NotesHomeShelf(), NotesProfileSection()])),
    );
    expect(find.byType(Text), findsNothing);
    expect(off.calls, isEmpty);
  });

  testWidgets('my library: lock, folder, make private, delete', (t) async {
    final s = notesServer();
    await pump(t, s, at: '/notes/mine');
    expect(find.byIcon(Icons.lock_rounded), findsNWidgets(2));
    await t.tap(key('folder-svt'));
    await t.pumpAndSettle();
    expect(find.text('3 p.'), findsNWidgets(2));
    await t.longPress(key('tile-${noteJson(1)['id']}'));
    await t.pumpAndSettle();
    await t.tap(key('change-public'));
    await t.pumpAndSettle();
    expect(s.of('note_set_public').single!['p_public'], isFalse);
    await t.longPress(key('tile-${noteJson(1)['id']}'));
    await t.pumpAndSettle();
    await t.tap(key('change-delete'));
    await t.pumpAndSettle();
    expect(s.of('note_delete'), isEmpty);
    await t.tap(key('ask-yes'));
    await t.pumpAndSettle();
    expect(s.of('note_delete'), hasLength(1));
    await t.tap(key('folder-list'));
    await t.pumpAndSettle();
    expect(key('row-${noteJson(1)['id']}'), findsOneWidget);
  });

  testWidgets('a student page: notes count, no followers number unless the server sends it', (t) async {
    final s = notesServer();
    await pump(t, s, at: '/u/sara_bac');
    expect(find.text('Notes'), findsOneWidget);
    expect(find.text('Abonnés'), findsNothing);
    await t.tap(key('student-follow'));
    await t.pumpAndSettle();
    expect(s.of('follow_user'), hasLength(1));
    s.answers['profile_public'] = {...s.answers['profile_public'] as Map<String, dynamic>, 'followers': 31};
    await pump(t, s, at: '/u/sara_bac');
    expect(find.text('Abonnés'), findsOneWidget);
    expect(find.text('31'), findsOneWidget);
  });

  testWidgets('founder: remove asks first, restore does not', (t) async {
    final s = notesServer();
    await pump(t, s, at: '/reports', size: const Size(400, 900));
    expect(find.textContaining('HIDDEN'), findsOneWidget);
    await t.tap(key('report-remove'));
    await t.pumpAndSettle();
    expect(s.of('admin_report_resolve'), isEmpty);
    await t.tap(key('ask-yes'));
    await t.pumpAndSettle();
    expect(s.of('admin_report_resolve').single!['p_action'], 'remove');
    await t.tap(key('report-restore'));
    await t.pumpAndSettle();
    expect(s.of('admin_report_resolve').last!['p_action'], 'restore');
  });

  group('public notes closed (social_notes_public off)', () {
    testWidgets('camera -> check -> saved private: no choice, no word about public', (t) async {
      final s = notesServer();
      await prefs.setBool('note_public_v1:u1', true); // chosen while it was open: must not count, and must stay for later
      picked = ['a', 'b'];
      await pump(t, s, at: '/notes/new', public: false, lang: 'en');
      expect(key('choice-public'), findsNothing);
      expect(key('choice-private'), findsNothing);
      expect(key('camera-choose'), findsNothing);
      expect(key('only-me'), findsOneWidget);
      await t.tap(key('camera-gallery'));
      await t.pumpAndSettle();
      await t.tap(key('camera-next'));
      await t.pumpAndSettle();
      expect(key('check-publish'), findsNothing);
      expect(key('check-private'), findsNothing);
      expect(find.textContaining(RegExp('public|others can see|nickname', caseSensitive: false)), findsNothing);
      await t.tap(key('check-save'));
      await t.pumpAndSettle();
      expect(s.of('note_begin').last!['p_public'], isFalse);
      expect((s.of('note_begin').last!['p_pages'] as List).length, 2);
      expect(media.checks, isEmpty);
      expect(find.byType(MyNotesPage), findsOneWidget);
      expect(prefs.getBool('note_public_v1:u1'), isTrue);
    });

    test('whatever asks for public, private is sent', () async {
      final s = notesServer();
      final c = ProviderContainer(overrides: overrides(s, public: false));
      addTearDown(c.dispose);
      final d = c.read(noteDraftProvider.notifier)..setSubject(FSubject.svt);
      expect(c.read(noteDraftProvider).public, isFalse);
      await d.add(['a']);
      expect((await d.send(public: true)).ok, isTrue);
      expect(s.of('note_begin').last!['p_public'], isFalse);
    });

    testWidgets('my library: folders, no filter, no lock; hold a note = delete only', (t) async {
      final s = notesServer();
      s.answers['notes_folder'] = <String, dynamic>{'ok': true, 'notes': [noteJson(2, mine: true, public: false)]};
      await pump(t, s, at: '/notes/mine', public: false, lang: 'en');
      for (final f in ['all', 'public', 'private']) {
        expect(key('library-$f'), findsNothing);
      }
      expect(key('folder-svt'), findsOneWidget);
      expect(find.byIcon(Icons.lock_rounded), findsNothing);
      expect(find.textContaining(RegExp('public|private', caseSensitive: false)), findsNothing);
      await t.tap(key('folder-svt'));
      await t.pumpAndSettle();
      expect(find.textContaining('reaction'), findsNothing);
      await t.longPress(key('tile-${noteJson(2)['id']}'));
      await t.pumpAndSettle();
      expect(key('change-public'), findsNothing);
      expect(key('change-delete'), findsOneWidget);
    });

    testWidgets('one note: no reactions', (t) async {
      final s = notesServer();
      s.answers['note_open'] = <String, dynamic>{'ok': true, 'note': noteJson(2, mine: true, public: false)};
      await pump(t, s, at: '/notes/n/x', public: false);
      expect(key('react-fire'), findsNothing);
      await pump(t, s, at: '/notes/n/x');
      expect(key('react-fire'), findsOneWidget);
    });

    testWidgets('Reels is the tab as before; Home has no shelf and asks nothing; the profile keeps my library', (t) async {
      final s = notesServer();
      final c = ProviderContainer(overrides: overrides(s, public: false));
      addTearDown(c.dispose);
      expect(c.read(notesPublicProvider), isFalse);
      await pump(
        t,
        s,
        public: false,
        home: const Scaffold(body: SingleChildScrollView(child: Column(children: [NotesHomeShelf(), NotesProfileSection()]))),
      );
      expect(key('home-notes'), findsNothing);
      expect(key('me-notes'), findsOneWidget);
      expect(s.calls.map((x) => x.$1), isNot(contains('notes_home')));
      expect(s.calls.map((x) => x.$1), isNot(contains('feed_notes')));
    });

    testWidgets('rules: accepted before a private note too, with a text about private notes', (t) async {
      final s = notesServer();
      for (final (public, shows, hides) in [
        (false, 'Other students do not see your notes', 'public posting is paused'),
        (true, 'public posting is paused', 'Other students do not see your notes'),
      ]) {
        await prefs.clear();
        await pump(t, s, public: public, lang: 'en', home: const PostRulesGate(child: Text('camera')));
        expect(find.text('camera'), findsNothing);
        expect(find.textContaining(shows), findsOneWidget);
        expect(find.textContaining(hides), findsNothing);
      }
      await t.tap(key('rules-yes'));
      await t.pumpAndSettle();
      expect(find.text('camera'), findsOneWidget);
      expect(s.of('social_terms_accept').last!['p_version'], 3);
    });

    test('the alert switch for reactions needs public notes', () {
      for (final public in [true, false]) {
        final c = ProviderContainer(overrides: overrides(notesServer(), public: public, follow: false));
        addTearDown(c.dispose);
        expect(c.read(socialAlertKeysProvider), public ? ['note_reactions'] : isEmpty);
      }
    });

    testWidgets('small phone, big text, 3 languages: nothing overflows', (t) async {
      for (final lang in ['ar', 'fr', 'en']) {
        picked = ['a', 'b', 'c'];
        for (final at in ['/notes/mine', '/notes/folder/svt', '/notes/new']) {
          await pump(t, notesServer(), at: at, public: false, lang: lang, size: const Size(320, 568), scale: 1.5);
          expect(t.takeException(), isNull, reason: '$lang $at');
        }
        await t.tap(key('camera-gallery'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$lang camera with pages');
        await t.tap(key('camera-next'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: '$lang check');
        expect(key('check-save'), findsOneWidget);
      }
    });
  });

  testWidgets('small phone, big text, 3 languages: nothing overflows', (t) async {
    for (final lang in ['ar', 'fr', 'en']) {
      for (final at in ['/notes/new', '/notes/mine', '/notes/folder/svt', '/u/sara_bac', '/notes/n/x', '/reports']) {
        await pump(t, notesServer(), at: at, lang: lang, size: const Size(320, 640), scale: 1.3);
        expect(t.takeException(), isNull, reason: '$at $lang');
      }
    }
    await pump(
      t,
      notesServer(),
      lang: 'ar',
      size: const Size(320, 640),
      scale: 1.3,
      home: const Scaffold(body: NotesFeedView()),
    );
    expect(t.takeException(), isNull);
  });
}
