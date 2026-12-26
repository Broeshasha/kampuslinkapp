import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider, isGuestProvider;
import '../../core/config/phase2_flags.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'social_api.dart';

/// Study Buddy (SQL 200): two friends, one common flame, no chat. The server
/// decides everything (studied or not, the flame, the moments); the phone
/// only shows its last answer.

/// The days on which the common flame changes colour.
const buddyMilestones = [7, 14, 30, 50, 66];

int? nextBuddyMilestone(int flame) => buddyMilestones.where((m) => m > flame).firstOrNull;

int _int(Object? v) => v is num ? v.toInt() : 0;

@immutable
class Buddy {
  const Buddy({
    required this.pair,
    required this.nickname,
    this.stream,
    this.flame = 0,
    this.best = 0,
    this.checking = false,
    this.startsTomorrow = false,
    this.studied = false,
    this.bothToday = false,
    this.restUsed = false,
    this.canNudge = false,
    this.nudged = false,
    this.week = const [],
  });

  factory Buddy.fromJson(Map<String, dynamic> j) => Buddy(
    pair: '${j['pair']}',
    nickname: '${j['nickname'] ?? ''}',
    stream: j['stream'] as String?,
    flame: _int(j['flame']),
    best: _int(j['best']),
    checking: j['checking'] == true,
    startsTomorrow: j['starts_tomorrow'] == true,
    studied: j['buddy_studied'] == true,
    bothToday: j['both_today'] == true,
    restUsed: j['rest_used'] == true,
    canNudge: j['can_nudge'] == true,
    nudged: j['nudged'] == true,
    week: [for (final d in (j['week'] as List? ?? const [])) '$d'],
  );

  final String pair, nickname;

  /// 'se' | 'm' | ... (never a wilaya or a school)
  final String? stream;
  final int flame, best;

  /// Yesterday is being counted again (someone may still sync): no bad news.
  final bool checking;
  final bool startsTomorrow, studied, bothToday, restUsed, canNudge, nudged;

  /// Monday first: both | one | none | rest | pause | today | ''.
  final List<String> week;
}

@immutable
class BuddyMoment {
  const BuddyMoment(this.type, this.pair, this.nickname, {this.n = 0, this.flame = 0, this.best = 0});

  factory BuddyMoment.fromJson(Map<String, dynamic> j) => BuddyMoment(
    '${j['type']}',
    '${j['pair']}',
    '${j['nickname'] ?? ''}',
    n: _int(j['n']),
    flame: _int(j['flame']),
    best: _int(j['best']),
  );

  /// kept | milestone | broken
  final String type;
  final String pair, nickname;
  final int n, flame, best;
}

@immutable
class BuddyCode {
  const BuddyCode(this.code, this.expiresAt);
  final String code;
  final DateTime? expiresAt;
}

@immutable
class BuddyData {
  const BuddyData({
    this.today = '',
    this.meStudied = false,
    this.buddies = const [],
    this.moments = const [],
    this.codes = const [],
    this.codesLeft = 3,
  });

  factory BuddyData.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> maps(String k) => [
      for (final e in (j[k] as List? ?? const []))
        if (e is Map) Map<String, dynamic>.from(e),
    ];
    return BuddyData(
      today: '${j['today'] ?? ''}',
      meStudied: j['me_studied'] == true,
      buddies: maps('buddies').map(Buddy.fromJson).toList(),
      moments: [
        for (final m in maps('moments').map(BuddyMoment.fromJson))
          if (const {'kept', 'milestone', 'broken'}.contains(m.type)) m,
      ],
      codes: [
        for (final c in maps('codes'))
          BuddyCode('${c['code']}', DateTime.tryParse('${c['expires_at']}')),
      ],
      codesLeft: _int(j['codes_left']),
    );
  }

  final String today;
  final bool meStudied;
  final List<Buddy> buddies;
  final List<BuddyMoment> moments;
  final List<BuddyCode> codes;
  final int codesLeft;

  static const maxBuddies = 3;
  bool get full => buddies.length >= maxBuddies;
}

@immutable
class BuddyView {
  const BuddyView({this.data, this.loading = false, this.error, this.fresh = false});

  /// null = nothing known yet (never invent a flame).
  final BuddyData? data;
  final bool loading;

  /// 'offline', 'off', 'guest', 'no_username' ... of the last call.
  final String? error;

  /// [data] came from the server in this run (moments may be shown).
  final bool fresh;
}

/// 'YYYY-MM-DD' in Algeria (UTC+1 all year).
String algiersDay(DateTime now) =>
    now.toUtc().add(const Duration(hours: 1)).toIso8601String().substring(0, 10);

/// The clock (a fixed one in tests).
final socialNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Study Buddy is shown: switch on, and a real account (a guest has no
/// username to show to a friend).
final buddyOnProvider = Provider<bool>(
  (ref) =>
      ref.watch(phase2FlagsProvider.select((f) => f.socialBuddy)) &&
      ref.watch(authControllerProvider.select((a) => a.userId)) != null &&
      !ref.watch(isGuestProvider),
);

class BuddyController extends Notifier<BuddyView> {
  DateTime? _last;
  Future<void>? _running;

  static const minGap = Duration(minutes: 2);

  String? get _uid => ref.read(authControllerProvider).userId;
  String get _key => 'buddy_last_v1:${_uid ?? ''}';

  @override
  BuddyView build() {
    final on = ref.watch(buddyOnProvider);
    ref.watch(authControllerProvider.select((a) => a.userId));
    ref.watch(socialRpcProvider);
    _last = null;
    _running = null;
    if (!on) return const BuddyView();
    Future.microtask(() {
      if (ref.mounted) unawaited(refresh());
    });
    return BuddyView(data: _cached(), loading: true);
  }

  /// The last answer, only while it is still the same day in Algeria:
  /// yesterday's «studied today» would be wrong.
  BuddyData? _cached() {
    try {
      final s = ref.read(sharedPrefsProvider).getString(_key);
      if (s == null) return null;
      final d = BuddyData.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
      return d.today == algiersDay(ref.read(socialNowProvider)()) ? d : null;
    } catch (_) {
      return null;
    }
  }

  /// Asks the server; at most once per [minGap] unless [force].
  Future<void> refresh({bool force = false}) async {
    if (!ref.read(buddyOnProvider)) return;
    final now = ref.read(socialNowProvider)();
    if (!force && _last != null && now.difference(_last!) < minGap) return;
    if (_running != null) {
      await _running;
      if (!force || !ref.mounted) return;
    }
    await (_running = _load(now).whenComplete(() => _running = null));
  }

  Future<void> _load(DateTime now) async {
    final uid = _uid;
    final a = await socialCall(ref.read(socialRpcProvider), 'buddy_list');
    if (!ref.mounted || uid != _uid) return;
    if (!a.ok) {
      final d = state.data;
      final sameDay = d != null && d.today == algiersDay(now);
      state = BuddyView(data: sameDay ? d : null, error: a.error, fresh: sameDay && state.fresh);
      return;
    }
    _last = now;
    state = BuddyView(data: BuddyData.fromJson(a.data), fresh: true);
    await ref.read(sharedPrefsProvider).setString(_key, jsonEncode(a.data));
  }

  Future<SocialAnswer> _act(String name, [Map<String, dynamic>? params, bool reload = true]) async {
    final a = await socialCall(ref.read(socialRpcProvider), name, params);
    if (a.ok && reload && ref.mounted) await refresh(force: true);
    return a;
  }

  /// A new code (48 h, one friend).
  Future<SocialAnswer> createInvite() => _act('buddy_create_invite');

  Future<SocialAnswer> preview(String code) => _act('buddy_preview', {'p_code': code}, false);

  Future<SocialAnswer> accept(String code) => _act('buddy_accept', {'p_code': code});

  Future<SocialAnswer> nudge(String pair) => _act('buddy_nudge', {'p_pair': pair});

  Future<SocialAnswer> leave(String pair) => _act('buddy_leave', {'p_pair': pair});

  Future<SocialAnswer> block(String pair) => _act('buddy_block', {'p_pair': pair});

  /// The sheet was shown: never again, on any phone.
  Future<void> seen(BuddyMoment m) async {
    final d = state.data;
    if (d != null) {
      state = BuddyView(
        data: BuddyData(
          today: d.today,
          meStudied: d.meStudied,
          buddies: d.buddies,
          moments: [for (final x in d.moments) if (!identical(x, m)) x],
          codes: d.codes,
          codesLeft: d.codesLeft,
        ),
        fresh: state.fresh,
        error: state.error,
      );
    }
    await _act('buddy_seen', {
      'p_pair': m.pair,
      'p_type': m.type,
      if (m.type == 'milestone') 'p_n': m.n,
    }, false);
  }
}

final buddyProvider = NotifierProvider<BuddyController, BuddyView>(BuddyController.new);

/// What a student types: "fh 7k2qxy", "7K2QXY" ... -> "7K2QXY" (null = not a
/// complete code). Same letters as SQL 200: no I, O, 0, 1.
String? cleanBuddyCode(String input) {
  var s = input.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (s.length == 8 && s.startsWith('FH')) s = s.substring(2);
  return RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(s) ? s : null;
}

/// The link a friend taps (App Link; on the website: get the app).
String buddyLink(String code) => 'https://kampus-link.com/b/${cleanBuddyCode(code) ?? ''}';

@visibleForTesting
String buddyCacheKey(String uid) => 'buddy_last_v1:$uid';
