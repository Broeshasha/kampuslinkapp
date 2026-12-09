// Channels like WhatsApp (CHANNELS_WA_BRIEF A1-A6, B7-B8): opening at the
// first unread post with the "New messages" line, all read -> bottom, the
// "↓ N" button, read-on-screen, new posts at the bottom vs scrolled up,
// channel list order with unread, badges, RTL, text 1.3. Test data only.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/home/shelves/channel_unread.dart';
import 'package:kampuslink/features/channels/channels_entry.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_feed_list.dart';
import 'package:kampuslink/ui/fhemt/channels/channel_screens.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/models.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart';

Widget app(Widget child, {String lang = 'en', double scale = 1.0}) =>
    MaterialApp(
      theme: FhemtTheme.light(),
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: FhemtLook(
        forceReduceMotion: true,
        child: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(body: child),
          ),
        ),
      ),
    );

final now = DateTime(2026, 12, 8, 21);

/// [n] posts one hour apart, the newest an hour ago, oldest first.
List<ChannelPost> posts(int n, {int start = 0}) => [
  for (var i = start; i < start + n; i++)
    ChannelPost(
      id: 'p$i',
      type: PostType.note,
      at: now.subtract(Duration(hours: 40 - i)),
      raw: const {},
    ),
];

Widget postBox(BuildContext context, ChannelPost p) => SizedBox(
  height: 200,
  child: Card(child: Center(child: Text('post ${p.id}'))),
);

class Harness extends StatefulWidget {
  const Harness({super.key, required this.posts, this.mark, this.seen});
  final List<ChannelPost> posts;
  final FeedReadMark? mark;
  final List<ChannelPost>? seen;

  @override
  State<Harness> createState() => HarnessState();
}

class HarnessState extends State<Harness> {
  late List<ChannelPost> list = widget.posts;
  final key = GlobalKey<ChannelFeedListState>();

  void add(List<ChannelPost> more) => setState(() => list = [...list, ...more]);

  @override
  Widget build(BuildContext context) => ChannelFeedList(
    key: key,
    posts: list,
    now: now,
    openMark: widget.mark,
    tracking: true,
    onSeen: widget.seen?.add,
    postBuilder: postBox,
  );
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUp(() {});

  Future<HarnessState> open(
    WidgetTester t,
    List<ChannelPost> list, {
    FeedReadMark? mark,
    List<ChannelPost>? seen,
    String lang = 'en',
    double scale = 1.0,
  }) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      app(Harness(posts: list, mark: mark, seen: seen), lang: lang, scale: scale),
    );
    await settle(t);
    return t.state<HarnessState>(find.byType(Harness));
  }

  double top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

  testWidgets('opens at the first unread post, "New messages" line above it, '
      'no scrolling by hand', (t) async {
    final list = posts(20);
    await open(t, list, mark: FeedReadMark(list[11].at, 'p11'));
    expect(find.byType(NewPostsDivider), findsOneWidget);
    expect(find.text('New messages'), findsOneWidget);
    final line = t.getTopLeft(find.byType(NewPostsDivider)).dy;
    // the line is near the top of the screen, the first unread just below
    expect(line, lessThan(ChannelFeedListState.headroom + 40));
    expect(top(t, 'post p12'), greaterThan(line));
    // the post before the line is (partly) above it
    expect(find.text('post p19'), findsNothing);
  });

  testWidgets('all read: opens at the newest post (bottom), no line, no ↓',
      (t) async {
    final list = posts(20);
    final h = await open(t, list, mark: FeedReadMark(list.last.at, 'p19'));
    expect(find.byType(NewPostsDivider), findsNothing);
    expect(find.text('post p19'), findsOneWidget);
    expect(t.getBottomLeft(find.text('post p19')).dy, greaterThan(600));
    expect(h.key.currentState!.atBottom, isTrue);
  });

  testWidgets('few unread (shorter than the screen): newest at the bottom, '
      'older posts fill the screen above', (t) async {
    final list = posts(20);
    final h = await open(t, list, mark: FeedReadMark(list[18].at, 'p18'));
    expect(find.byType(NewPostsDivider), findsOneWidget);
    expect(find.text('post p19'), findsOneWidget);
    expect(find.text('post p17'), findsOneWidget);
    expect(h.key.currentState!.atBottom, isTrue);
  });

  testWidgets('posts are read when on screen (not at open); ↓ N counts the '
      'unread below; tap = to the newest', (t) async {
    final list = posts(20);
    final seen = <ChannelPost>[];
    final h = await open(t, list, mark: FeedReadMark(list[5].at, 'p5'), seen: seen);
    final st = h.key.currentState!;
    // on screen now: p6, p7, p8 (+ part of p9): the newest half-visible one
    expect(seen, isNotEmpty);
    final newest = seen.last;
    expect(int.parse(newest.id.substring(1)), inInclusiveRange(7, 9));
    expect(seen.any((p) => p.id == 'p19'), isFalse);
    expect(st.atBottom, isFalse);
    final n = st.unreadBelow;
    expect(n, 19 - int.parse(newest.id.substring(1)));
    expect(find.text('$n'), findsOneWidget); // on the ↓ button
    await t.tap(find.byType(JumpDownButton));
    await t.pumpAndSettle();
    expect(st.atBottom, isTrue);
    expect(seen.last.id, 'p19');
    expect(st.unreadBelow, 0);
    expect(find.text('post p19'), findsOneWidget);
  });

  testWidgets('new post while at the bottom: scrolls smoothly to show it',
      (t) async {
    final list = posts(20);
    final h = await open(t, list, mark: FeedReadMark(list.last.at, 'p19'));
    h.add([
      ChannelPost(id: 'p99', type: PostType.note, at: now, raw: const {}),
    ]);
    await t.pumpAndSettle();
    expect(find.text('post p99'), findsOneWidget);
    expect(h.key.currentState!.atBottom, isTrue);
  });

  testWidgets('new post while scrolled up: nothing moves, only N changes',
      (t) async {
    final list = posts(20);
    final h = await open(t, list, mark: FeedReadMark(list.last.at, 'p19'));
    await t.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await t.pumpAndSettle();
    final st = h.key.currentState!;
    expect(st.atBottom, isFalse);
    final visible = find.textContaining('post p1').evaluate().first;
    final label = ((visible.widget) as Text).data!;
    final before = top(t, label);
    expect(st.unreadBelow, 0);
    h.add([
      ChannelPost(id: 'p99', type: PostType.note, at: now, raw: const {}),
    ]);
    await t.pumpAndSettle();
    expect(top(t, label), before);
    expect(st.unreadBelow, 1);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('Arabic: line in Arabic, ↓ on the end side (left), text 1.3 '
      'not cut', (t) async {
    final list = posts(20);
    await open(t, list, mark: FeedReadMark(list[5].at, 'p5'), lang: 'ar', scale: 1.3);
    expect(find.text('رسائل جديدة'), findsOneWidget);
    final b = t.getCenter(find.byType(JumpDownButton));
    expect(b.dx, lessThan(180));
    expect(t.takeException(), isNull);
  });

  group('channel list (B7-B8)', () {
    final index = [
      {'id': 'official', 'kind': 'official', 'subject': 'general', 'name': 'Fhemt'},
      {'id': 'se-maths', 'kind': 'subject', 'stream': 'se', 'subject': 'maths', 'name': 'Maths'},
      {'id': 'se-physics', 'kind': 'subject', 'stream': 'se', 'subject': 'physics', 'name': 'Physics'},
      {'id': 'se-arabic', 'kind': 'subject', 'stream': 'se', 'subject': 'arabic', 'name': 'Arabic'},
    ];
    final mine = {'official': false, 'se-maths': false, 'se-physics': false, 'se-arabic': false};

    test('unread channels first, most recent post first; official stays', () {
      final list = channelsFor(index, mine, 'se', 'en', unread: {
        'official': ChannelUnread(count: 2, lastAt: now),
        'se-physics': ChannelUnread(count: 1, lastAt: now.subtract(const Duration(hours: 1))),
        'se-arabic': ChannelUnread(count: 4, lastAt: now.subtract(const Duration(minutes: 5))),
        'se-maths': const ChannelUnread(count: 0),
      });
      expect(list.map((c) => c.id), ['official', 'se-arabic', 'se-physics', 'se-maths']);
      expect(list[1].unread, 4);
    });

    testWidgets('badges in the list (count pill)', (t) async {
      final list = channelsFor(index, mine, 'se', 'en', unread: {
        'se-arabic': ChannelUnread(count: 4, lastAt: now, lastPreview: 'Hello'),
      });
      await t.pumpWidget(app(ChannelListView(channels: list, now: now)));
      await t.pump();
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Hello'), findsOneWidget);
    });

    testWidgets('Study entry: header icon with the total unread badge',
        (t) async {
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            phase2FlagsProvider.overrideWithValue(
              const Phase2Flags(channels: true),
            ),
            myChannelsProvider.overrideWith(() => _Mine(mine)),
            channelsRepositoryProvider.overrideWithValue(_Repo(index)),
            channelUnreadSourceProvider.overrideWithValue(
              _Unread({'se-arabic': 4, 'se-physics': 2}),
            ),
          ],
          child: app(
            const Row(
              children: [
                ChannelsEntryButton(),
                ChannelsEntryButton(subject: FSubject.physics),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.text('6'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });
  });
}

class _Mine extends MyChannelsController {
  _Mine(this.v);
  final Map<String, bool> v;
  @override
  Map<String, bool> build() => v;
}

class _Repo implements ChannelsRepository {
  _Repo(this.list);
  final List<Map<String, dynamic>> list;
  @override
  List<Map<String, dynamic>> savedIndex() => list;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Unread implements ChannelUnreadSource {
  _Unread(this.counts);
  final Map<String, int> counts;
  @override
  Map<String, ChannelUnread> unread(Iterable<String> ids, String lang) => {
    for (final id in ids) id: ChannelUnread(count: counts[id] ?? 0),
  };
  @override
  Future<void> markRead(String id, DateTime at, {String? post}) async {}
}
