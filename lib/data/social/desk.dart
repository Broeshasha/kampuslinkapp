import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/config/phase2_flags.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../ui/fhemt/tokens.dart' show FSubject;
import 'buddy.dart' show socialNowProvider;
import 'media_client.dart';
import 'notes.dart' show Reaction;
import 'photo_prep.dart' show PreparedPhoto;
import 'post_rules.dart' show noteTerms;
import 'social_api.dart';

/// Study Desk (SQL 206): one photo of my desk, 24 hours, back camera only.
/// The server decides who is shown and in which group; what I have already
/// seen stays on this phone.

final deskOnProvider = Provider<bool>(
  (ref) =>
      ref.watch(phase2FlagsProvider.select((f) => f.socialDesk)) &&
      ref.watch(authControllerProvider.select((a) => a.userId)) != null,
);

@immutable
class DeskSnap {
  const DeskSnap({required this.id, required this.at, required this.expires, this.subject, this.my, this.counts = const {}, this.hidden = false});
  factory DeskSnap.fromJson(Map<String, dynamic> j) => DeskSnap(
    id: '${j['id']}',
    at: DateTime.parse('${j['at']}'),
    expires: DateTime.parse('${j['expires']}'),
    subject: j['subject'] == null ? null : FSubject.parse(j['subject']),
    my: Reaction.values.where((r) => r.name == j['my']).firstOrNull,
    counts: {for (final r in Reaction.values) r: (j[r.name] as num?)?.toInt() ?? 0},
    hidden: j['state'] == 'hidden',
  );
  final String id;
  final DateTime at, expires;
  final FSubject? subject;
  final Reaction? my;

  /// Mine only: how many, never who.
  final Map<Reaction, int> counts;
  final bool hidden;

  PhotoRef get photo => PhotoRef(id, 1, kind: 'desk');
  DeskSnap reacted(Reaction? r) =>
      DeskSnap(id: id, at: at, expires: expires, subject: subject, my: r, counts: counts, hidden: hidden);
}

List<DeskSnap> _snaps(Object? list, DateTime now) => [
  for (final s in (list as List? ?? const []))
    if (s is Map) DeskSnap.fromJson(Map<String, dynamic>.from(s)),
].where((s) => s.expires.isAfter(now)).toList();

@immutable
class DeskStory {
  const DeskStory({required this.nickname, required this.tier, required this.snaps, this.stream});
  final String nickname;
  final String? stream;

  /// buddy | following | stream | other
  final String tier;
  final List<DeskSnap> snaps;
}

@immutable
class DeskState {
  const DeskState({this.mine = const [], this.stories = const [], this.canPost = false, this.leftToday = 0, this.seen = const {}, this.pending = 0, this.refused = false});
  final List<DeskSnap> mine;
  final List<DeskStory> stories;
  final bool canPost;
  final int leftToday;
  final Set<String> seen;

  /// Mine that wait for the photo check.
  final int pending;

  /// The desk that was waiting cannot be published (said until I tap it).
  final bool refused;

  bool isSeen(DeskStory s) => s.snaps.every((x) => seen.contains(x.id));

  DeskState copy({List<DeskSnap>? mine, List<DeskStory>? stories, Set<String>? seen, bool? refused}) => DeskState(
    mine: mine ?? this.mine,
    stories: stories ?? this.stories,
    canPost: canPost,
    leftToday: leftToday,
    seen: seen ?? this.seen,
    pending: pending,
    refused: refused ?? this.refused,
  );
}

/// Same groups as the server sent; inside a group the new ones first.
List<DeskStory> unseenFirst(List<DeskStory> all, Set<String> seen) {
  bool old(DeskStory s) => s.snaps.every((x) => seen.contains(x.id));
  final tiers = <String>[];
  for (final s in all) {
    if (!tiers.contains(s.tier)) tiers.add(s.tier);
  }
  return [
    for (final t in tiers) ...[
      ...all.where((s) => s.tier == t && !old(s)),
      ...all.where((s) => s.tier == t && old(s)),
    ],
  ];
}

class DeskController extends Notifier<DeskState?> {
  /// Home comes back often: at most one question every 3 minutes.
  static const minGap = Duration(minutes: 3);
  DateTime? _last;
  int _turn = 0;
  String get _waitKey => 'desk_waiting_v1:${ref.read(authControllerProvider).userId ?? ''}';
  String get _seenKey => 'desk_seen_v1:${ref.read(authControllerProvider).userId ?? ''}';

  @override
  DeskState? build() {
    final on = ref.watch(deskOnProvider);
    ref.watch(authControllerProvider.select((a) => a.userId));
    _last = null;
    _turn++;
    if (on) unawaited(Future.microtask(refresh));
    return null;
  }

  Future<void> refresh({bool force = false}) async {
    if (!ref.mounted || !ref.read(deskOnProvider)) return;
    final now = ref.read(socialNowProvider)();
    if (!force && _last != null && now.difference(_last!) < minGap) return;
    _last = now;
    final turn = ++_turn;
    final a = await socialCall(ref.read(socialRpcProvider), 'desk_stories');
    if (!ref.mounted || turn != _turn) return;
    if (!a.ok) {
      _last = null;
      return;
    }
    final stories = [
      for (final s in (a.data['stories'] as List? ?? const []))
        if (s is Map)
          DeskStory(nickname: '${s['u']}', stream: s['stream'] as String?, tier: '${s['tier']}', snaps: _snaps(s['snaps'], now)),
    ].where((s) => s.snaps.isNotEmpty).toList();
    // only the ids that still exist are kept
    final live = {for (final s in stories) for (final x in s.snaps) x.id};
    final seen = {...?ref.read(sharedPrefsProvider).getStringList(_seenKey)}.intersection(live);
    final mine = _snaps(a.data['mine'], now);
    final pending = (a.data['pending'] as num?)?.toInt() ?? 0;
    // «en vérification» ended: is it online, or was it refused?
    final wait = ref.read(sharedPrefsProvider).getString(_waitKey);
    final over = wait != null && pending == 0;
    final refused = over && mine.every((s) => s.id != wait) && ((a.data['refused'] as num?)?.toInt() ?? 0) > 0;
    if (over && !refused) unawaited(ref.read(sharedPrefsProvider).remove(_waitKey));
    state = DeskState(
      mine: mine,
      stories: unseenFirst(stories, seen),
      canPost: a.data['can_post'] == true,
      leftToday: (a.data['left_today'] as num?)?.toInt() ?? 0,
      seen: seen,
      pending: pending,
      refused: refused,
    );
  }

  /// I have read «non publiée».
  void refusedSeen() {
    unawaited(ref.read(sharedPrefsProvider).remove(_waitKey));
    state = state?.copy(refused: false);
  }

  /// The circle turns grey; the order changes only at the next refresh, so
  /// nothing jumps while the student is looking.
  void sawIt(String id) {
    final s = state;
    if (s == null || s.seen.contains(id)) return;
    final seen = {...s.seen, id};
    state = s.copy(seen: seen);
    unawaited(ref.read(sharedPrefsProvider).setStringList(_seenKey, seen.toList()));
  }

  void _change(String id, DeskSnap Function(DeskSnap) f) {
    final s = state;
    if (s == null) return;
    state = s.copy(
      stories: [
        for (final t in s.stories)
          DeskStory(nickname: t.nickname, stream: t.stream, tier: t.tier, snaps: [for (final x in t.snaps) x.id == id ? f(x) : x]),
      ],
    );
  }

  Future<SocialAnswer> react(DeskSnap d, Reaction? r) async {
    _change(d.id, (x) => x.reacted(r));
    final a = await socialCall(ref.read(socialRpcProvider), 'react_item', {'p_kind': 'desk', 'p_item': d.id, 'p_reaction': r?.name});
    if (!a.ok && ref.mounted) _change(d.id, (x) => x.reacted(d.my));
    return a;
  }

  /// Reported (this photo) or blocked (this student): gone from my screen.
  void drop({String? id, String? nickname}) {
    final s = state;
    if (s == null) return;
    state = s.copy(
      stories: [
        for (final t in s.stories)
          if (t.nickname != nickname)
            DeskStory(nickname: t.nickname, stream: t.stream, tier: t.tier, snaps: [for (final x in t.snaps) if (x.id != id) x]),
      ].where((t) => t.snaps.isNotEmpty).toList(),
    );
  }

  Future<SocialAnswer> delete(String id) async {
    final a = await socialCall(ref.read(socialRpcProvider), 'desk_delete', {'p_snap': id});
    if (a.ok && ref.mounted) {
      final s = state;
      if (s != null) state = s.copy(mine: [for (final x in s.mine) if (x.id != id) x]);
      unawaited(ref.read(mediaClientProvider).forget(id));
    }
    return a;
  }

  /// [id] stays the same for a retry of the same photo ([newDeskId]).
  Future<SocialAnswer> post(String id, PreparedPhoto p, FSubject? subject) async {
    final rpc = ref.read(socialRpcProvider);
    final begin = await socialCall(rpc, 'desk_begin', {
      'p_snap': id,
      'p_width': p.width,
      'p_height': p.height,
      'p_subject': subject?.name,
    });
    // bad_id on a retry = it may be live already (only the answer was lost)
    if (!begin.ok && begin.error != 'bad_id') return noteTerms(ref, begin);
    if (begin.ok && begin.data['done'] != true) {
      final e = await ref.read(mediaClientProvider).upload(id, p);
      if (e != null) return SocialAnswer(const {}, e);
    }
    var done = await socialCall(rpc, 'desk_publish', {'p_snap': id});
    if (!ref.mounted) return done;
    done = await checkedNow(ref, id, done, 'desk_publish', {'p_snap': id});
    if (done.ok && ref.mounted) {
      if (done.check == 'pending') await ref.read(sharedPrefsProvider).setString(_waitKey, id);
      if (ref.mounted) unawaited(refresh(force: true));
    }
    return done;
  }
}

String newDeskId() => const Uuid().v4();

final deskProvider = NotifierProvider<DeskController, DeskState?>(DeskController.new);
