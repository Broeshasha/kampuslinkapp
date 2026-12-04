import '../../core/analytics/analytics.dart';

/// Phase 2 analytics events (Firebase, never a user id). Names are fixed:
/// the weekly report reads them.
abstract final class P2Events {
  static Future<void> firstMatchStarted(String stream) =>
      Analytics.log('first_match_started', {'stream': stream});

  /// [won] vs the labelled bot; [score] = right answers of 5.
  static Future<void> firstMatchFinished(String stream, int score, bool won) =>
      Analytics.log('first_match_finished', {
        'stream': stream,
        'score': score,
        'won': won ? 1 : 0,
      });

  static Future<void> daily5Started(String stream) =>
      Analytics.log('daily5_started', {'stream': stream});

  static Future<void> daily5Finished(String stream, int score, int seconds) =>
      Analytics.log('daily5_finished', {
        'stream': stream,
        'score': score,
        'seconds': seconds,
      });

  /// [length] = answers in a row (3, 4, 5).
  static Future<void> combo(String where, int length) =>
      Analytics.log('combo', {'where': where, 'length': length});

  /// [kind]: flame, xp, milestone, freeze_bonus, badge, gold_cover.
  static Future<void> rewardShown(String kind) =>
      Analytics.log('reward_shown', {'kind': kind});

  /// [slot]: after_school, after_dinner, late_evening.
  static Future<void> reminderTimeSet(String slot) =>
      Analytics.log('reminder_time_set', {'slot': slot});

  /// [by]: 'action' or 'time' (opened by itself after N days).
  static Future<void> stageReached(
    String stage,
    int daysSinceInstall,
    String by,
  ) => Analytics.log('stage_reached', {
    'stage': stage,
    'days_since_install': daysSinceInstall,
    'by': by,
  });

  static Future<void> challengeCreated(String subject, int questions) =>
      Analytics.log('challenge_created', {
        'subject': subject,
        'questions': questions,
      });

  static Future<void> challengeOpened(String from) =>
      Analytics.log('challenge_opened', {'from': from});

  static Future<void> installFromLink(String kind) =>
      Analytics.log('install_from_link', {'kind': kind});

  static Future<void> roomJoined(String subject) =>
      Analytics.log('room_joined', {'subject': subject});

  static Future<void> roomFinished(String subject, int minutes) =>
      Analytics.log('room_finished', {'subject': subject, 'minutes': minutes});

  /// [kind]: daily5, nb. [at]: Algiers "HH:MM" (never a date or an id).
  static Future<void> reminderScheduled(String kind, String at) =>
      Analytics.log('reminder_scheduled', {'kind': kind, 'at': at});

  /// [kind]: daily5, nb (local reminder whose time passed), nb_push (the
  /// FCM backup shown).
  static Future<void> reminderFired(String kind) =>
      Analytics.log('reminder_fired', {'kind': kind});

  /// For the Night Battle screens: the student joined tonight's game.
  /// [stream]: se, m, mtm; [shared]: the shared night.
  static Future<void> nbJoined(String stream, bool shared) =>
      Analytics.log('nb_joined', {'stream': stream, 'shared': shared ? 1 : 0});

  static Future<void> spotlightTap(String slideType) =>
      Analytics.log('spotlight_tap', {'slide_type': slideType});

  // ------------------------------------------------ games (numbers / codes)
  /// [mode] = LevelMode name; [level] 1-10 of its world.
  static Future<void> levelStarted(String subject, int level, String mode) =>
      Analytics.log('level_started', {'subject': subject, 'level': level, 'mode': mode});

  /// [stars] 0-3 now; [won]: 1 win, 0 loss, -1 draw / no bot.
  static Future<void> levelFinished(String subject, int level, int right, int total, int stars, int won) =>
      Analytics.log('level_finished', {
        'subject': subject,
        'level': level,
        'right': right,
        'total': total,
        'stars': stars,
        'won': won,
      });

  /// A level got more stars than before.
  static Future<void> levelUp(String subject, int level, int stars) =>
      Analytics.log('level_up', {'subject': subject, 'level': level, 'stars': stars});

  /// [mode] = LevelMode name, [length] = questions drawn, [botLevel] 1-100.
  static Future<void> modePlayed(String mode, int length, int botLevel) =>
      Analytics.log('mode_played', {'mode': mode, 'length': length, 'bot_level': botLevel});

  static Future<void> episodeCardsOpened(String subject, int cards) =>
      Analytics.log('episode_cards_opened', {'subject': subject, 'cards': cards});

  static Future<void> episodeGamePlayed(String subject, int right, int total) =>
      Analytics.log('episode_game_played', {'subject': subject, 'right': right, 'total': total});

  /// [reaction] = index in the fixed list (no free text); [where] = 'level'.
  static Future<void> reactionSent(String where, int reaction) =>
      Analytics.log('reaction_sent', {'where': where, 'reaction': reaction});
}
