import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../data/channels/channel_reads.dart';
import '../../data/channels/channels_repository.dart';
import '../../data/home/shelves/channel_unread.dart';
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../ui/fhemt/channels/channel_feed_list.dart' show FeedReadMark;
import '../../ui/fhemt/channels/channel_screens.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart';
import '../../ui/back_or_home.dart';
import '../../ui/responsive.dart';
import '../../ui/states.dart';
import '../daily5/fhemt_frame.dart';
import '../../data/notif_v2/notif_channels.dart' show notifV2Provider;
import '../notif_v2/notif_ask.dart';

/// The channels a student sees: the official ones, their stream's subject
/// channels as suggestions, and every channel they joined. Joined channels
/// carry their real unread state ([unread]); those with unread posts move
/// up, most recent post first (brief B8). Official / countdown channels
/// stay where they are (first, in the list's order).
List<FhemtChannel> channelsFor(
  List<Map<String, dynamic>> index,
  Map<String, bool> mine,
  String? stream,
  String lang, {
  Map<String, ChannelUnread> unread = const {},
}) {
  final fixed = <FhemtChannel>[], fresh = <FhemtChannel>[], rest = <FhemtChannel>[];
  for (final c in index) {
    final id = '${c['id']}';
    final joined = mine.containsKey(id);
    if (!joined && c['kind'] == 'subject' && c['stream'] != stream) continue;
    final u = joined ? unread[id] : null;
    final ch = FhemtChannel.fromJson({
      ...c,
      'joined': joined,
      'push': mine[id] == true,
      if (u != null) ...{
        'unread': u.count,
        if (u.lastPreview.isNotEmpty) 'latest': u.lastPreview,
        if (u.lastAt != null) 'latest_at': u.lastAt!.toIso8601String(),
      },
    }, lang);
    if (c['kind'] == 'official' || c['kind'] == 'countdown') {
      fixed.add(ch);
    } else if ((ch.unread ?? 0) > 0) {
      fresh.add(ch);
    } else {
      rest.add(ch);
    }
  }
  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  fresh.sort(
    (a, b) => (b.latestAt ?? epoch).compareTo(a.latestAt ?? epoch),
  );
  return [...fixed, ...fresh, ...rest];
}

/// The joined channels for Home, in the index order (names from the list
/// saved on the phone; an id the saved list does not know yet still shows).
List<FhemtChannel> joinedChannels(
  List<Map<String, dynamic>> index,
  Map<String, bool> mine,
  String lang,
) {
  final known = {for (final c in index) '${c['id']}': c};
  return [
    for (final c in index)
      if (mine.containsKey('${c['id']}'))
        FhemtChannel.fromJson({...c, 'joined': true}, lang),
    for (final id in mine.keys)
      if (!known.containsKey(id))
        FhemtChannel.fromJson({
          'id': id,
          'name': id,
          'subject': id.split('-').last,
          'joined': true,
        }, lang),
  ];
}

/// Channel list (switch p2_channels).
class ChannelsPage extends ConsumerStatefulWidget {
  const ChannelsPage({super.key});

  @override
  ConsumerState<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends ConsumerState<ChannelsPage> {
  late Future<List<Map<String, dynamic>>?> _index = _load();

  Future<List<Map<String, dynamic>>?> _load() {
    unawaited(ref.read(channelsRepositoryProvider).flush());
    return ref.read(channelsRepositoryProvider).index();
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final mine = ref.watch(myChannelsProvider);
    final stream = ref.watch(bacStreamProvider);
    final unreadSource = ref.watch(channelUnreadSourceProvider);
    return FhemtFrame(
      child: Scaffold(
        // «Channels» (the list's first section is «My channels»)
        appBar: AppBar(title: Text(s.notifChannels)),
        body: FutureBuilder<List<Map<String, dynamic>>?>(
          future: _index,
          builder: (context, snap) {
            final loading = snap.connectionState != ConnectionState.done;
            final index = snap.data;
            final view = ChannelListView(
              channels: index == null
                  ? const []
                  : channelsFor(
                      index,
                      mine,
                      stream,
                      s.lang,
                      unread: unreadSource.unread(mine.keys, s.lang),
                    ),
              now: DateTime.now(),
              load: loading
                  ? FLoad.loading
                  : index == null
                  ? FLoad.error
                  : FLoad.ready,
              onOpen: (c) => context.push('/channels/${c.id}'),
              onJoin: (c) {
                Analytics.log('channel_join');
                ref.read(myChannelsProvider.notifier).join(c.id);
                // Notifications V2: a moment of value for the permission
                // (the join never waits for the answer)
                if (ref.read(notifV2Provider)) {
                  unawaited(askNotifAtMoment(context, ref, NotifAskReason.channel));
                }
              },
              onPush: (c, on) => ref.read(myChannelsProvider.notifier).setPush(c.id, on),
              onRetry: () => setState(() => _index = _load()),
            );
            // nothing spins for more than 5 s (founder, build 15)
            // tablets / laptops: a centred column (phones: unchanged)
            return ResponsivePage(
              child: loading
                  ? SlowGuard(
                      onRetry: () => setState(() => _index = _load()),
                      child: view,
                    )
                  : view,
            );
          },
        ),
      ),
    );
  }
}

/// One channel's feed: posts of the last 7 days up to now, real counts,
/// taps saved at once and sent now or later.
class ChannelFeedPage extends ConsumerStatefulWidget {
  const ChannelFeedPage({super.key, required this.channelId});

  final String channelId;

  @override
  ConsumerState<ChannelFeedPage> createState() => _ChannelFeedPageState();
}

class _ChannelFeedPageState extends ConsumerState<ChannelFeedPage> {
  Map<String, dynamic>? _info;
  List<Map<String, dynamic>>? _posts;
  Map<String, dynamic> _counts = {};
  FLoad _load = FLoad.loading;

  ChannelsRepository get _repo => ref.read(channelsRepositoryProvider);

  /// The read position store (kept: dispose sends its marks).
  late final ChannelReadStore _reads = ref.read(channelReadStoreProvider);

  /// Where the student stopped at open (the "New messages" line stays
  /// there for this visit, like WhatsApp).
  FeedReadMark? _openMark;

  /// Scheduled posts become visible at their time (the feed file already
  /// holds them): the saved feed is read again every minute, no network.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    final m = _reads.mark(widget.channelId); // fixed now, before any post is seen
    _openMark = m == null ? null : FeedReadMark(m.at, m.post);
    // the posts saved on the phone at once (offline too), then the network
    _posts = _repo.savedFeed(widget.channelId);
    if (_posts != null) _load = FLoad.ready;
    unawaited(_refresh());
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => _reloadSaved());
  }

  @override
  void dispose() {
    _tick?.cancel();
    // channel closed: its read marks go out now (batched with the others)
    unawaited(_reads.flush(force: true));
    super.dispose();
  }

  void _reloadSaved() {
    final posts = _repo.savedFeed(widget.channelId);
    if (!mounted || posts == null || _posts == null) return;
    final old = _posts!;
    if (posts.length == old.length &&
        (posts.isEmpty || posts.last['id'] == old.last['id'])) {
      return;
    }
    setState(() => _posts = posts);
    _reads.feedChanged();
  }

  Future<void> _refresh() async {
    // read once: the student may close the page while the network answers
    final repo = _repo;
    await repo.flush();
    if (!mounted) return;
    final index = await repo.index();
    if (!mounted) return;
    final posts = await repo.feed(widget.channelId);
    if (!mounted) return;
    setState(() {
      _info = index?.firstWhere(
        (c) => c['id'] == widget.channelId,
        orElse: () => {'id': widget.channelId},
      );
      // offline: the posts saved on the phone, at their place
      _posts = posts ?? _posts;
      _load = posts == null
          ? (_posts == null ? FLoad.error : FLoad.offline)
          : FLoad.ready;
    });
    if (posts == null) return;
    _reads.feedChanged();
    final counts = await repo.counts(widget.channelId, [
      for (final p in posts) '${p['id']}',
    ]);
    if (!mounted) return;
    setState(() {
      if (counts != null) _counts = counts;
      if (counts == null && _load == FLoad.ready) _load = FLoad.offline;
    });
  }

  Future<void> _act(ChannelPost p, String action, [Object? value]) async {
    final r = await _repo.act(widget.channelId, p.id, action, value);
    if (!mounted) return;
    setState(() {
      if (r != null && r.isNotEmpty) _counts = {..._counts, p.id: r};
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final mine = ref.watch(myChannelsProvider);
    final local = _repo.localActs();
    final id = widget.channelId;
    final channel = FhemtChannel.fromJson({
      ...?_info,
      'id': id,
      'joined': mine.containsKey(id),
      'push': mine[id] == true,
    }, s.lang);
    final posts = [
      for (final p in _posts ?? const <Map<String, dynamic>>[])
        ?ChannelPost.fromJson(
          mergePost(p, _counts['${p['id']}'] as Map<String, dynamic>?,
              local['${p['id']}'] as Map<String, dynamic>?),
        ),
    ];
    return FhemtFrame(
      child: Scaffold(
        body: _slowGuard(RefreshIndicator(
          onRefresh: _refresh,
          child: ChannelFeedView(
            channel: channel,
            posts: posts,
            now: DateTime.now(),
            load: _load,
            onBack: () => backOrHome(context),
            onRetry: _refresh,
            openMark: _openMark,
            onSeen: (p) => unawaited(
              _reads.markRead(id, p.at, post: p.id),
            ),
            onBell: (on) => ref.read(myChannelsProvider.notifier).setPush(id, on),
            onLeave: () {
              ref.read(myChannelsProvider.notifier).leave(id);
              backOrHome(context);
            },
            onReact: (p, e) => _act(p, 'react', e),
            onReply: (p, k) => _act(p, 'reply', k),
            onAnswer: (p, c) {
              Analytics.log('channel_poll_answer');
              _act(p, 'poll', c);
            },
            onReport: (p) async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (d) => AlertDialog(
                  content: Text(s.thisIsWrong),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(d).pop(false),
                      child: Text(MaterialLocalizations.of(d).cancelButtonLabel),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(d).pop(true),
                      child: Text(MaterialLocalizations.of(d).okButtonLabel),
                    ),
                  ],
                ),
              );
              if (ok == true) await _act(p, 'report');
            },
            onOpenLesson: (p) {
              final m = p.raw['module_id'], l = p.raw['lesson_id'];
              if (m is int && l is int) context.push('/modules/$m/lesson/$l');
            },
          ),
        )),
      ),
    );
  }

  /// The first load obeys the 5 s rule (founder, build 15). Tablets /
  /// laptops: the feed as a centred column (phones: unchanged).
  Widget _slowGuard(Widget child) => ResponsivePage(
    child: _load == FLoad.loading
        ? SlowGuard(onRetry: _refresh, backBar: true, child: child)
        : child,
  );
}
