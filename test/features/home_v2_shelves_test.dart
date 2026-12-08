// Home v2 part 2: ranker rules, chip filter, channels shelf position, server +
// local merge, local shelves, channel unread rule, item prefs, art manifest,
// tint contrast. Data here is test data only.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/home/art_manifest.dart';
import 'package:kampuslink/data/home/shelves/channel_unread.dart';
import 'package:kampuslink/data/home/shelves/home_item_prefs.dart';
import 'package:kampuslink/data/home/shelves/local_shelves.dart';
import 'package:kampuslink/data/home/shelves/shelf_merge.dart';
import 'package:kampuslink/data/home/shelves/shelf_model.dart';
import 'package:kampuslink/data/home/shelves/shelf_ranker.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_tint.dart';
import 'package:kampuslink/ui/fhemt/home_strings.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

ShelfItem item(String id, {FSubject? subject, ItemKind kind = ItemKind.other, int? minutes, int? unread, DateTime? at}) =>
    ShelfItem(id: id, title: id, subject: subject, kind: kind, minutes: minutes, unread: unread, at: at);

HomeShelfV2 shelf(String id, ShelfKind kind, {List<ShelfItem>? items, RankHint? hint, FSubject? subject, String? embed}) =>
    HomeShelfV2(
      id: id,
      kind: kind,
      items: items ?? [item('$id-1')],
      hint: hint,
      subject: subject,
      embed: embed,
      data: kind == ShelfKind.hero ? const {'title': 'plan'} : const {},
    );

final noon = DateTime(2026, 12, 15, 12);
const ranker = SimpleRulesRanker();

List<String> ids(List<HomeShelfV2> l) => [for (final s in l) s.id];

void main() {
  final all = [
    shelf('seasonal', ShelfKind.seasonal),
    shelf('channels', ShelfKind.channels, items: [item('channel:a', unread: 0)]),
    shelf('papers', ShelfKind.bacPapers),
    shelf('friends', ShelfKind.friendsLeague, items: const [], embed: 'league'),
    shelf('progress', ShelfKind.progress),
    shelf('nb', ShelfKind.event, items: const [], embed: 'nb'),
    shelf('review', ShelfKind.reviewSoon),
    shelf('ready', ShelfKind.readyToLearn),
    shelf('continue', ShelfKind.continueRow),
    shelf('fix', ShelfKind.listRows),
    shelf('cards', ShelfKind.tallCards),
    shelf('picks', ShelfKind.quickPicks),
    shelf('hero', ShelfKind.hero, items: const []),
  ];

  group('SimpleRulesRanker', () {
    test('brief order; nothing unread -> channels low', () {
      expect(ids(ranker.rank(all, ShelfContext(now: noon))), [
        'hero', 'picks', 'cards', 'fix', 'continue', 'ready', 'review', 'nb',
        'progress', 'papers', 'channels', 'friends', 'seasonal',
      ]);
    });

    test('something unread -> channels right after hero + quick picks', () {
      final l = [
        for (final s in all)
          s.id == 'channels'
              ? shelf('channels', ShelfKind.channels, items: [item('channel:a', unread: 3)])
              : s,
      ];
      final out = ids(ranker.rank(l, ShelfContext(now: noon)));
      expect(out.take(3), ['hero', 'picks', 'channels']);
    });

    test('evening: tonight\'s Night Battle right after the hero; new student: spotlight after the hero', () {
      final evening = DateTime(2026, 12, 15, 19);
      expect(ids(ranker.rank(all, ShelfContext(now: evening))).take(2), ['hero', 'nb']);
      final l = [...all, shelf('spot', ShelfKind.spotlight, items: const [], embed: 'spotlight')];
      expect(ids(ranker.rank(l, ShelfContext(now: noon, newStudent: true))).take(2), ['hero', 'spot']);
      expect(ids(ranker.rank(l, ShelfContext(now: noon))).indexOf('spot'), greaterThan(4));
    });

    test('server hints: position puts a shelf at its slot (hero stays first), weight moves it up', () {
      final l = [
        ...all.where((s) => s.id != 'seasonal'),
        shelf('seasonal', ShelfKind.seasonal, hint: const RankHint(position: 0)),
        shelf('hero2', ShelfKind.hero, items: const [], hint: const RankHint(position: 5)),
      ];
      final out = ids(ranker.rank(l, ShelfContext(now: noon)));
      expect(out.first, 'hero');
      expect(out[1], 'seasonal');
      final w = [
        ...all.where((s) => s.id != 'papers'),
        shelf('papers', ShelfKind.bacPapers, hint: const RankHint(weight: 1)),
      ];
      final o2 = ids(ranker.rank(w, ShelfContext(now: noon)));
      expect(o2.indexOf('papers'), lessThan(o2.indexOf('nb')));
      expect(o2.indexOf('papers'), greaterThan(o2.indexOf('ready')));
    });

    test('empty shelves and "not now" items are hidden', () {
      final l = [
        shelf('hero', ShelfKind.hero, items: const []),
        shelf('empty', ShelfKind.listRows, items: const []),
        shelf('fix', ShelfKind.listRows, items: [item('q1'), item('q2')]),
        shelf('gone', ShelfKind.reviewSoon, items: [item('q3')]),
        const HomeShelfV2(id: 'nb', kind: ShelfKind.event), // no embed: nothing to draw
      ];
      final out = ranker.rank(l, ShelfContext(now: noon, hidden: {'q1', 'q3'}));
      expect(ids(out), ['hero', 'fix']);
      expect(out[1].items.map((i) => i.id), ['q2']);
    });

    test('subject chip filters the whole Home; 5 min keeps short things only', () {
      final l = [
        shelf('hero', ShelfKind.hero, items: const [], subject: FSubject.maths),
        shelf('picks', ShelfKind.quickPicks, items: [
          item('a', subject: FSubject.physics, kind: ItemKind.level),
          item('b', subject: FSubject.maths, kind: ItemKind.cards, minutes: 2),
          item('c', kind: ItemKind.review, minutes: 10),
        ]),
        shelf('fix', ShelfKind.listRows, items: [item('d', subject: FSubject.svt)]),
        shelf('nb', ShelfKind.event, items: const [], embed: 'nb', subject: FSubject.physics),
        HomeShelfV2(id: 'legacy', kind: ShelfKind.legacy, legacy: const {'type': 'banner'}),
      ];
      final phy = ranker.rank(l, ShelfContext(now: noon, chip: HomeChip.subject(FSubject.physics)));
      expect(ids(phy), ['picks', 'nb']);
      expect(phy.first.items.map((i) => i.id), ['a']);
      final maths = ranker.rank(l, ShelfContext(now: noon, chip: HomeChip.subject(FSubject.maths)));
      expect(ids(maths), ['hero', 'picks']);
      final five = ranker.rank(l, ShelfContext(now: noon, chip: HomeChip.fiveMin));
      expect(ids(five), ['hero', 'picks']);
      expect(five[1].items.map((i) => i.id), ['b']);
      // hero without its own subject: today's plan subject decides
      final h = ranker.rank([shelf('hero', ShelfKind.hero, items: const [])],
          ShelfContext(now: noon, chip: HomeChip.subject(FSubject.svt), planSubject: FSubject.svt));
      expect(ids(h), ['hero']);
    });

    test('channel items: unread, then plan subject, then NB subject, then recently opened', () {
      final items = [
        item('channel:open', subject: FSubject.english),
        item('channel:nb', subject: FSubject.physics),
        item('channel:plan', subject: FSubject.maths),
        item('channel:new', subject: FSubject.svt, unread: 2),
        item('channel:old', subject: FSubject.arabic),
      ];
      final out = SimpleRulesRanker.orderChannels(
        items,
        ShelfContext(
          now: noon,
          planSubject: FSubject.maths,
          nbSubject: FSubject.physics,
          recentOpens: {'channel:open': noon, 'channel:old': noon.subtract(const Duration(days: 2))},
        ),
      );
      expect(out.map((i) => i.id), ['channel:new', 'channel:plan', 'channel:nb', 'channel:open', 'channel:old']);
    });
  });

  group('merge server + local', () {
    final local = [
      shelf('hero', ShelfKind.hero, items: const []),
      shelf('your_channels', ShelfKind.channels, items: [item('channel:a', unread: 1)]),
      shelf('quick_picks', ShelfKind.quickPicks),
    ];

    test('server sends nothing: the local rules build the whole Home', () {
      expect(ids(mergeShelves(local, const [])), ids(local));
      expect(serverShelves(null, 'ar'), isEmpty);
    });

    test('phone-wins kinds keep phone data + take server hints; others are replaced or added', () {
      final feed = HomeFeed.fromJson({
        'shelves': [
          {'id': 'hero', 'type': 'hero', 'rank': {'weight': 0.5}, 'data': {'subject': 'physics', 'done': true}, 'subject': 'physics'},
          {'id': 'quick_picks', 'type': 'quick_picks', 'items': [{'id': 's1', 'title': {'ar': 'س', 'fr': 'S'}, 'route': '/daily5'}]},
          {'id': 'fix', 'type': 'list_rows', 'items': [{'id': 'q', 'title': 'Q', 'route': 'https://x.example'}]},
          {'id': 'your_channels', 'type': 'your_channels', 'rank': {'position': 2}},
          {'id': 'banner', 'type': 'banner', 'data': {'days_left': 100}},
          {'id': 'x', 'type': 'future_type'},
        ],
      });
      final server = serverShelves(feed, 'fr');
      expect(server.map((s) => s.kind), [
        ShelfKind.hero, ShelfKind.quickPicks, ShelfKind.listRows, ShelfKind.channels, ShelfKind.legacy,
      ]);
      expect(server[2].items.single.route, isNull); // never a web address
      final m = mergeShelves(local, server);
      expect(ids(m), ['hero', 'your_channels', 'quick_picks', 'fix', 'legacy:banner']);
      expect(m[0].subject, FSubject.physics);
      expect(m[0].hint?.weight, 0.5);
      expect(m[0].data['title'], 'plan'); // phone data kept
      expect(m[1].items.single.unread, 1); // phone unread kept
      expect(m[1].hint?.position, 2);
      expect(m[2].items.single.title, 'S'); // server replaces quick picks
    });

    test('a phone-wins server shelf the phone has nothing for is dropped (except the hero hint)', () {
      final server = [
        shelf('your_channels', ShelfKind.channels, items: const []),
        shelf('hero', ShelfKind.hero, items: const []),
      ];
      expect(ids(mergeShelves(const [], server)), ['hero']);
    });
  });

  group('local shelves', () {
    const s = HomeStrings('en');
    test('non-bac student: no hero, no cards; nothing made up', () {
      final out = buildLocalShelves(const LocalHomeInputs(), s);
      expect(out, isEmpty);
    });

    test('bac student: hero = Daily 5 plan, quick picks need 3 tiles, cards per subject', () {
      const subjects = [
        HomeSubject(moduleId: 3004, name: 'Maths'),
        HomeSubject(moduleId: 3002, name: 'Physics'),
      ];
      final out = buildLocalShelves(
        const LocalHomeInputs(bac: true, daily5Answered: 2, subjects: subjects, worldMap: true, planSubject: FSubject.maths),
        s,
      );
      final hero = out.firstWhere((x) => x.kind == ShelfKind.hero);
      expect(hero.data['steps_done'], 2);
      expect(hero.subject, FSubject.maths);
      final picks = out.firstWhere((x) => x.kind == ShelfKind.quickPicks);
      expect(picks.items.length, inInclusiveRange(3, 9));
      expect(picks.items.any((i) => i.kind == ItemKind.bot && i.title.contains('bot')), isTrue);
      final cards = out.firstWhere((x) => x.kind == ShelfKind.tallCards);
      expect(cards.items.map((i) => i.route), ['/reels', '/reels?module=3004', '/reels?module=3002']);
      expect(cards.data['play_all'], '/reels');
      // only cards + review without world map -> 2 tiles -> no quick picks shelf
      final few = buildLocalShelves(const LocalHomeInputs(bac: true, subjects: subjects), s);
      expect(few.any((x) => x.kind == ShelfKind.quickPicks), isFalse);
    });

    test('channels shelf carries the real unread state and See all', () {
      final out = buildLocalShelves(
        LocalHomeInputs(
          channels: const [HomeChannel(id: 'se-maths', name: 'Maths', subject: FSubject.maths)],
          unread: {'se-maths': ChannelUnread(count: 4, lastPreview: 'Limits', lastAt: noon)},
        ),
        s,
      );
      final c = out.single;
      expect(c.kind, ShelfKind.channels);
      expect(c.seeAll, '/channels');
      expect(c.items.single.unread, 4);
      expect(c.items.single.subtitle, 'Limits');
      expect(c.items.single.route, '/channels/se-maths');
    });
  });

  group('phone stores', () {
    Future<SharedPreferences> prefs([Map<String, Object> v = const {}]) async {
      SharedPreferences.setMockInitialValues(v);
      return SharedPreferences.getInstance();
    }

    test('local unread: posts newer than the read mark; never opened = last 48 h; future posts never', () async {
      String at(Duration d) => noon.add(d).toUtc().toIso8601String();
      final p = await prefs({
        LocalChannelUnreadSource.feedKey('a'): jsonEncode({
          'posts': [
            {'id': '1', 'at': at(const Duration(days: -5)), 'title': 'old'},
            {'id': '2', 'at': at(const Duration(hours: -20)), 'title': 'yesterday'},
            {'id': '3', 'at': at(const Duration(hours: -1)), 'concept': 'Limits\nmore'},
            {'id': '4', 'at': at(const Duration(hours: 3)), 'title': 'later today'},
          ],
        }),
      });
      final src = LocalChannelUnreadSource(p, now: () => noon);
      var u = src.unread(['a', 'b'], 'ar');
      expect(u['a']!.count, 2);
      expect(u['a']!.lastPreview, 'Limits');
      expect(u['b']!.count, 0);
      await src.markRead('a', noon.subtract(const Duration(hours: 2)));
      expect(src.unread(['a'], 'ar')['a']!.count, 1);
      await src.markRead('a', noon.subtract(const Duration(days: 3))); // never backwards
      expect(src.unread(['a'], 'ar')['a']!.count, 1);
      await src.markRead('a', noon);
      u = src.unread(['a'], 'ar');
      expect(u['a']!.count, 0);
      expect(u['a']!.lastOpened, noon);
    });

    test('item prefs: not now hides for 7 days, save toggles, opens kept', () async {
      final p = await prefs();
      final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(p)]);
      addTearDown(c.dispose);
      final n = c.read(homeItemPrefsProvider.notifier)..now = () => noon;
      await n.notNow('q1');
      expect(c.read(homeItemPrefsProvider).hiddenAt(noon), {'q1'});
      expect(c.read(homeItemPrefsProvider).hiddenAt(noon.add(const Duration(days: 8))), isEmpty);
      expect(await n.toggleSaved(item('q2', subject: FSubject.svt, kind: ItemKind.question)), isTrue);
      expect(c.read(homeItemPrefsProvider).savedItems('ar').single.subject, FSubject.svt);
      expect(await n.toggleSaved(item('q2')), isFalse);
      await n.opened('channel:a');
      // a new container reads the same from the phone
      final c2 = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(p)]);
      addTearDown(c2.dispose);
      expect(c2.read(homeItemPrefsProvider).opens['channel:a'], noon);
      expect(c2.read(homeItemPrefsProvider).saved, isEmpty);
    });
  });

  test('art manifest: chapter -> 3 shapes + tint; outside paths refused', () {
    final m = ArtManifest.fromJson({
      'v': 1,
      'chapters': {
        '3002-ch2': {
          'square': 'v1/art/physics/3002-ch2_square.svg',
          'wide': 'v1/art/physics/3002-ch2_wide.svg',
          'tall': 'https://evil.example/x.svg',
          'tint': '#3A6FF2',
        },
        'bad': {'square': 'v1/art/../secret.svg'},
      },
    });
    final e = m['3002-ch2']!;
    expect(e.url(ArtShape.square), 'https://files.kampus-link.com/v1/art/physics/3002-ch2_square.svg');
    expect(e.url(ArtShape.tall), isNull);
    expect(e.tint, const Color(0xFF3A6FF2));
    expect(m['bad'], isNull);
    expect(ArtManifest.fromJson('broken').chapters, isEmpty);
  });

  test('top tint: the theme text stays AA (>= 4.5:1) on every subject, light and dark, with the glow', () {
    for (final fc in [FhemtColors.light, FhemtColors.dark]) {
      for (final s in [...FSubject.values.map(fc.subject), fc.brand]) {
        final top = homeTintTop(fc, s);
        final glow = Color.alphaBlend(s.withValues(alpha: fc.isDark ? 0.14 : 0.08), top);
        expect(contrastRatio(fc.text, top), greaterThanOrEqualTo(4.5), reason: '$s');
        expect(contrastRatio(fc.text, glow), greaterThanOrEqualTo(4.5), reason: '$s glow');
      }
    }
  });
}
