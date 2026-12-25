import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/config/phase2_flags.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../providers.dart' show kampusApiProvider;
import '../reminders/exact_plan.dart' show algiersDayKey;
import 'prompts.dart';

/// Google's own rating sheet. Tests replace it.
abstract interface class PlayReviewApi {
  Future<bool> available();
  Future<void> request();
}

class _GooglePlayReview implements PlayReviewApi {
  const _GooglePlayReview();
  @override
  Future<bool> available() => InAppReview.instance.isAvailable();
  @override
  Future<void> request() => InAppReview.instance.requestReview();
}

final playReviewApiProvider = Provider<PlayReviewApi>((ref) => const _GooglePlayReview());

/// app_config `review_prompt_on` (missing = off).
final reviewPromptOnProvider = Provider<bool>(
  (ref) => ref.watch(phase2FlagsProvider.select((f) => f.reviewPrompt)),
);

/// When the app may CALL Google Play's rating sheet (SQL 223). Google
/// decides whether a sheet shows and never tells us. The app says nothing
/// before or after, offers nothing for it, and never asks twice a day. The
/// real rules (3 days, 5 lessons, 60 days, 3 times) live on the server.
class PlayReview {
  PlayReview({
    required this.prefs,
    required this.api,
    required this.rpc,
    required this.on,
    required this.build,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SharedPreferences prefs;
  final PlayReviewApi api;

  /// null = offline or no server.
  final PromptRpc? Function() rpc;
  final bool Function() on;
  final Future<int?> Function() build;
  final DateTime Function() _clock;

  static const _firstWinKey = 'review_first_win_at';
  static const _triedKey = 'review_try_day';
  static const _sessionsKey = 'brain_sessions_done';

  /// The first win on this phone happened in this run of the app.
  static DateTime? _firstHere;
  static void resetSession() => _firstHere = null;

  /// Brain sessions finished on this phone (the server only knows lessons).
  int get sessions => prefs.getInt(_sessionsKey) ?? 0;
  Future<void> sessionDone() => prefs.setInt(_sessionsKey, sessions + 1);

  String get _today => algiersDayKey(_clock());

  /// Everything the phone knows, before any wait or call. Marks the very
  /// first win: nothing is asked in that session.
  bool mayAsk() {
    final now = _clock();
    if (!prefs.containsKey(_firstWinKey)) {
      _firstHere = now;
      prefs.setString(_firstWinKey, now.toIso8601String()).ignore();
      return false;
    }
    final first = _firstHere;
    if (first != null && now.difference(first) < const Duration(hours: 6)) return false;
    return on() &&
        rpc() != null &&
        prefs.getString(_triedKey) != _today &&
        !PromptSession.usedAt(now) &&
        !PromptSession.shownOn(prefs, now) &&
        PromptKind.values.every((k) => prefs.getString(Prompts.dayKey(k)) != _today);
  }

  /// [free]: the result screen is still there with nothing over it, asked
  /// again before every step. true = Google was called. Never throws.
  Future<bool> ask(bool Function() free) async {
    try {
      if (!mayAsk() || !free()) return false;
      if (!await api.available()) return false;
      final b = await build();
      final call = rpc();
      if (b == null || call == null || !free() || !mayAsk()) return false;
      await prefs.setString(_triedKey, _today); // yes, no or error: not again today
      final r = await call('review_claim', {'p_build': b, 'p_sessions': sessions})
          .timeout(const Duration(seconds: 5));
      if (r['ok'] != true || r['show'] != true || !free()) return false;
      // the day is taken: no other prompt of ours today
      await prefs.setString(PromptSession.reviewDayKey, _today);
      PromptSession.use(_clock());
      await api.request();
      await call('prompt_answer', {'p_kind': 'review', 'p_answer': 'accepted'});
      return true;
    } catch (e) {
      appLog.info('play review: ${e.runtimeType}'); // offline, no function yet, no Play
      return false;
    }
  }

  /// The plain link in the settings: only counted.
  Future<void> linkTapped() async {
    try {
      await rpc()?.call('review_link_tap');
    } catch (e) {
      appLog.info('review link: ${e.runtimeType}');
    }
  }
}

final playReviewProvider = Provider<PlayReview>(
  (ref) => PlayReview(
    prefs: ref.watch(sharedPrefsProvider),
    api: ref.watch(playReviewApiProvider),
    rpc: () => ref.mounted && ref.read(isOnlineProvider) ? ref.read(kampusApiProvider)?.notifRpc : null,
    on: () => ref.mounted && ref.read(reviewPromptOnProvider),
    build: () async => int.tryParse((await ref.read(packageInfoProvider.future))?.buildNumber ?? ''),
  ),
);
