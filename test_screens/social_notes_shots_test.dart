// Founder screenshots of Study Notes, Following and the Study Desk (SAMPLE
// data and drawn pages, never real photos), 360x800, French and Arabic:
//   flutter test test_screens/social_notes_shots_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_social/ (never committed).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/features/social/desk_circles.dart';
import 'package:kampuslink/features/social/notes_feed.dart';
import 'package:kampuslink/features/social/notes_pages.dart';
import 'package:kampuslink/features/social/post_rules_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/social/desk_test.dart' as d;
import '../test/social/notes_test.dart' as n;
import 'app_harness.dart' show loadShotFonts;
import 'shot_env.dart';

final _out = shotDir('C:/kampuslink/docs/claude/screens_social');

void main() {
  setUpAll(loadShotFonts);
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({'note_public_v1:u1': true});
    n.prefs = await SharedPreferences.getInstance();
    n.tools = n.FakeTools();
    n.media = n.FakeMedia();
    n.picked = ['a', 'b', 'c'];
  });

  Future<void> shot(WidgetTester t, String name) async {
    // the pictures are decoded outside the test clock
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('$_out/${shotName(name)}.png'));
  }

  for (final lang in ['fr', 'ar']) {
    testWidgets('notes $lang', (t) async {
      final s = n.notesServer();
      await n.pump(
        t,
        s,
        lang: lang,
        home: const Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                SizedBox(height: 16),
                NotesHomeShelf(),
                Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: NotesProfileSection()),
              ],
            ),
          ),
        ),
      );
      await shot(t, 'notes_home_shelf_and_profile_$lang');
      await n.pump(t, s, lang: lang, home: const Scaffold(body: SafeArea(child: NotesFeedView())));
      await shot(t, 'notes_feed_$lang');
      for (final (at, name) in [
        ('/notes/mine', 'library'),
        ('/notes/folder/svt', 'folder'),
        ('/notes/n/x', 'viewer'),
        ('/u/sara_bac', 'student'),
      ]) {
        await n.pump(t, s, at: at, lang: lang);
        await shot(t, 'notes_${name}_$lang');
      }
      await n.pump(t, s, at: '/notes/new', lang: lang);
      await t.tap(n.key('camera-gallery'));
      await t.pumpAndSettle();
      await shot(t, 'notes_camera_$lang');
      await t.tap(n.key('camera-next'));
      await t.pumpAndSettle();
      await shot(t, 'notes_check_$lang');
    });

    testWidgets('desk $lang', (t) async {
      final s = d.deskServer();
      await d.pump(
        t,
        s,
        lang: lang,
        home: const Scaffold(body: SafeArea(child: Column(children: [DeskCircles()]))),
      );
      await shot(t, 'desk_circles_$lang');
      await t.tap(n.key('desk-sara_bac'));
      await t.pumpAndSettle();
      await shot(t, 'desk_viewer_$lang');
      await d.pump(t, s, at: '/desk/new', lang: lang);
      await shot(t, 'desk_camera_$lang');
      await t.tap(n.key('camera-shutter'));
      await t.pumpAndSettle();
      await shot(t, 'desk_check_$lang');
    });
  }

  // +22: private notes only (social_notes_public off)
  for (final lang in ['fr', 'ar', 'en']) {
    testWidgets('private only $lang', (t) async {
      final s = n.notesServer();
      s.answers['notes_folder'] = <String, dynamic>{
        'ok': true,
        'notes': [for (var i = 1; i < 4; i++) n.noteJson(i, mine: true, public: false)],
      };
      s.answers['note_open'] = <String, dynamic>{'ok': true, 'note': n.noteJson(1, mine: true, public: false)};
      await n.pump(t, s, public: false, lang: lang, home: const PostRulesGate(child: SizedBox()));
      await shot(t, 'private_1_rules_$lang');
      await n.pump(t, s, public: false, at: '/notes/new', lang: lang);
      await t.tap(n.key('camera-gallery'));
      await t.pumpAndSettle();
      await shot(t, 'private_2_camera_$lang');
      await t.tap(n.key('camera-next'));
      await t.pumpAndSettle();
      await shot(t, 'private_3_check_$lang');
      for (final (at, name) in [('/notes/mine', '4_library'), ('/notes/folder/svt', '5_folder'), ('/notes/n/x', '6_note')]) {
        await n.pump(t, s, public: false, at: at, lang: lang);
        await shot(t, 'private_${name}_$lang');
      }
      await n.pump(
        t,
        s,
        public: false,
        lang: lang,
        home: const Scaffold(body: SafeArea(child: Padding(padding: EdgeInsets.all(16), child: NotesProfileSection()))),
      );
      await shot(t, 'private_7_profile_$lang');
    });
  }

  testWidgets('founder reports', (t) async {
    await n.pump(t, n.notesServer(), at: '/reports');
    await shot(t, 'founder_reports');
  });
}
