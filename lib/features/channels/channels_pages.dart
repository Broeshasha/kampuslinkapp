import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../data/channels/channels_repository.dart';
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../ui/fhemt/channels/channel_screens.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/models.dart';
import '../../ui/states.dart';
import '../daily5/fhemt_frame.dart';

/// The channels a student sees: the official ones, their stream's subject
/// channels as suggestions, and every channel they joined.
List<FhemtChannel> channelsFor(
  List<Map<String, dynamic>> index,
  Map<String, bool> mine,
  String? stream,
  String lang,
) => [
  for (final c in index)
    if (mine.containsKey('${c['id']}') ||
        c['kind'] != 'subject' ||
        c['stream'] == stream)
      FhemtChannel.fromJson({
        ...c,
        'joined': mine.containsKey('${c['id']}'),
        'push': mine['${c['id']}'] == true,
      }, lang),
];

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
              channels: index == null ? const [] : channelsFor(index, mine, stream, s.lang),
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
              },
              onPush: (c, on) => ref.read(myChannelsProvider.notifier).setPush(c.id, on),
              onRetry: () => setState(() => _index = _load()),
            );
            // nothing spins for more than 5 s (founder, build 15)
            return loading
                ? SlowGuard(
                    onRetry: () => setState(() => _index = _load()),
                    child: view,
                  )
                : view;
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

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    await _repo.flush();
    final index = await _repo.index();
    final posts = await _repo.feed(widget.channelId);
    if (!mounted) return;
    setState(() {
      _info = index?.firstWhere(
        (c) => c['id'] == widget.channelId,
        orElse: () => {'id': widget.channelId},
      );
      _posts = posts;
      _load = posts == null ? FLoad.error : FLoad.ready;
    });
    if (posts == null) return;
    final counts = await _repo.counts(widget.channelId, [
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
            onBack: () => Navigator.of(context).maybePop(),
            onRetry: _refresh,
            onBell: (on) => ref.read(myChannelsProvider.notifier).setPush(id, on),
            onLeave: () {
              ref.read(myChannelsProvider.notifier).leave(id);
              Navigator.of(context).maybePop();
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

  /// The first load obeys the 5 s rule (founder, build 15).
  Widget _slowGuard(Widget child) => _load == FLoad.loading
      ? SlowGuard(onRetry: _refresh, backBar: true, child: child)
      : child;
}
