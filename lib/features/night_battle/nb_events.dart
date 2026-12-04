import '../../core/analytics/analytics.dart';

/// Night Battle analytics (numbers and short codes only, never a name).
abstract final class NbEvents {
  /// [status]: game, no_game, friday, off, offline.
  static Future<void> lobbyView(String status) =>
      Analytics.log('nb_lobby_view', {'status': status});

  static Future<void> joined(String subject) =>
      Analytics.log('nb_joined', {'subject': subject});

  /// [i] question index, [ok] 1 right / 0 wrong / -1 no answer, [ms] answer time.
  static Future<void> answer(int i, int ok, int ms) =>
      Analytics.log('nb_answer', {'i': i, 'ok': ok, 'ms': ms});

  /// [e] index in the fixed reaction set (0-5).
  static Future<void> reactionSent(int e) =>
      Analytics.log('nb_reaction_sent', {'e': e});

  static Future<void> gameEnd(int rank, int score) =>
      Analytics.log('nb_game_end', {'rank': rank, 'score': score});

  static Future<void> replayStarted(String subject) =>
      Analytics.log('nb_replay_started', {'subject': subject});
}
