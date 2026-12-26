// Founder screenshots of Study Buddy (SAMPLE data, Phase 1 of
// docs/claude/HANDOVER_SOCIAL.md), 360x800, French and Arabic:
//   flutter test test_screens/social_buddy_shots_test.dart --update-goldens
// writes C:/kampuslink/docs/claude/screens_social/ (never committed).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/notif_v2/notif_channels.dart' show socialNotifChannel;
import 'package:kampuslink/features/social/buddy_home_card.dart';
import 'package:kampuslink/features/social/buddy_profile_section.dart';
import 'package:kampuslink/features/social/buddy_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/data/notif_v2_test.dart' show FakePlatform;
import '../test/social/buddy_test.dart' as b;
import 'app_harness.dart' show loadShotFonts;
import 'shot_env.dart';

final _out = shotDir('C:/kampuslink/docs/claude/screens_social');

void main() {
  setUpAll(loadShotFonts);
  setUp(() async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    b.prefs = await SharedPreferences.getInstance();
    b.platform = FakePlatform();
    assert(socialNotifChannel.id == 'social_v3');
  });

  Future<void> shot(WidgetTester t, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_out/${shotName(name)}.png'),
  );

  for (final lang in ['fr', 'ar']) {
    b.FakeSocial server({List<Map<String, dynamic>> moments = const []}) {
      final s = b.FakeSocial(
        b.listJson(
          buddies: [
            b.buddyJson(canNudge: true),
            b.buddyJson(pair: 'p2', nick: 'amine_math', flame: 6, best: 9, studied: true, both: true),
          ],
          moments: moments,
          codes: [
            {'code': 'FH-7K2QXY', 'expires_at': '2027-01-16T17:00:00Z'},
          ],
        ),
      );
      s.answers['get_social_prefs'] = <String, dynamic>{'ok': true, 'asked': true};
      s.answers['buddy_preview'] = <String, dynamic>{'ok': true, 'nickname': 'sara_bac', 'stream': 'se'};
      return s;
    }

    testWidgets('buddy screens $lang', (t) async {
      await b.pump(
        t,
        server(),
        lang: lang,
        home: Scaffold(
          body: SafeArea(
            child: ListView(
              children: const [
                SizedBox(height: 16),
                BuddyHomeCard(),
                Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: BuddyProfileSection()),
              ],
            ),
          ),
        ),
      );
      await shot(t, 'buddy_home_card_and_profile_$lang');
      await b.pump(t, server(), at: '/buddies', lang: lang);
      await shot(t, 'buddy_page_$lang');
      await b.pump(t, server(), at: '/b/7K2QXY', lang: lang);
      await shot(t, 'buddy_accept_$lang');
      await b.pump(
        t,
        server(),
        lang: lang,
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(onPressed: () => showBuddyInvite(c), child: const Text('.')),
          ),
        ),
      );
      await t.tap(find.text('.'));
      await t.pumpAndSettle();
      await shot(t, 'buddy_invite_$lang');
      for (final (type, extra) in [
        ('kept', {'flame': 15}),
        ('milestone', {'n': 7, 'flame': 7}),
        ('broken', {'best': 21}),
      ]) {
        await b.pump(
          t,
          server(
            moments: [
              {'type': type, 'pair': 'p1', 'nickname': 'sara_bac', ...extra},
            ],
          ),
          lang: lang,
        );
        await shot(t, 'buddy_moment_${type}_$lang');
      }
    });
  }
}
