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
}
