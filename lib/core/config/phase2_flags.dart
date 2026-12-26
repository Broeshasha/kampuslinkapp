import 'dart:convert' show utf8;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/catalog/catalog.dart';
import '../auth/auth_controller.dart';

/// Phase 2 switches from app_config (DESIGN_SPEC 12). All OFF unless the
/// server says so (except the 3 game-detail keys, see fromConfig). Each key can be:
///   true            -> on for everyone
///   ["sha256:<hex>"] -> on only for these accounts (fingerprint of the
///                      user id; the founder first)
///   false / missing -> off
/// Debug builds can force them from the design gallery.
class Phase2Flags {
  const Phase2Flags({
    this.newLook = false,
    this.homeV2 = false,
    this.channels = false,
    this.streakV2 = false,
    this.liteDefault = false,
    this.onboarding = false,
    this.challenge = false,
    this.challengeBig = false,
    this.nightBattle = false,
    this.exactReminders = false,
    this.worldMap = false,
    this.episodeCards = false,
    this.gameModes = false,
    this.smartTimers = false,
    this.botPersonality = false,
    this.socialBuddy = false,
    this.socialNotes = false,
    this.socialNotesPublic = false,
    this.socialDesk = false,
    this.socialFollow = false,
    this.showFollowerCount = false,
    this.lessonClips = false,
    this.reviewPrompt = false,
    this.v2Practice = true,
  });

  factory Phase2Flags.fromConfig(Map<String, dynamic>? c, String? userId) {
    bool on(String key) => flagOn(c?[key], userId);
    // Game details (modes, timers, bot lines) only matter where the world
    // map is open; they are ON in production (SQL 117). A config that
    // does not have the key yet (old cached catalog on the phone) keeps
    // them ON; only an explicit false / list turns one off.
    bool onUnlessOff(String key) =>
        c == null || !c.containsKey(key) ? true : flagOn(c[key], userId);
    return Phase2Flags(
      newLook: on('p2_new_look'),
      homeV2: on('p2_home_v2'),
      channels: on('p2_channels'),
      streakV2: on('p2_streak_v2'),
      liteDefault: on('p2_lite_default'),
      onboarding: on('p2_onboarding'),
      challenge: on('p2_challenge'),
      challengeBig: on('p2_challenge_40'),
      nightBattle: on('p2_night_battle'),
      exactReminders: on('p2_exact_reminders'),
      worldMap: on('p2_world_map'),
      episodeCards: on('p2_episode_cards'),
      gameModes: onUnlessOff('p2_game_modes'),
      smartTimers: onUnlessOff('p2_smart_timers'),
      botPersonality: onUnlessOff('p2_bot_personality'),
      socialBuddy: on('social_buddy'),
      socialNotes: on('social_notes'),
      socialNotesPublic: on('social_notes_public'),
      socialDesk: on('social_desk'),
      socialFollow: on('social_follow'),
      showFollowerCount: on('show_follower_count'),
      lessonClips: on('lesson_clips'),
      reviewPrompt: on('review_prompt_on'),
      v2Practice: onUnlessOff('v2_practice_exams'),
    );
  }

  final bool newLook, homeV2, channels, streakV2, liteDefault;

  /// 1.5.0 onboarding: stream -> username -> first match (no wilaya, no
  /// reminder / motivation / download steps).
  final bool onboarding;

  /// «تحدَّ صديقًا» entry points (job 6): Home, end of lesson, result screens.
  final bool challenge;

  /// Challenge a friend: the 20 / 30 / 40 question lengths. Turn on ONLY
  /// after the kl-challenge Worker accepts 5..40 items (today: 5 or 10).
  final bool challengeBig;

  /// Night Battle (daily 20:30 game) and everything around it.
  final bool nightBattle;

  /// Daily 5 reminder at the exact slot time with the quiet rule (off =
  /// the reminders work exactly as before).
  final bool exactReminders;

  /// Games A-C: world map per subject (Study -> subject -> Play), level
  /// games vs the labelled bot, the Home "Continue" card.
  final bool worldMap;

  /// Games C: top card of each lesson (its flash cards + a 5-question game)
  /// and «Test yourself now» at the end of the lesson.
  final bool episodeCards;

  /// Games F: the level modes (speed true/false, survival, time attack,
  /// find the mistake, boss) and the lengths (5 / 10 / 15 / bac exercise).
  /// Off = every level is a classic 10-question game.
  final bool gameModes;

  /// Games G: per-question timers from kind + reading time + figure, and
  /// the «no timer» option. Off = the pool's own timer per question.
  final bool smartTimers;

  /// Games D: the bot's short lines, reactions and the «quiet bot» setting.
  /// Off = the bot is only its label and its score.
  final bool botPersonality;

  /// Social (docs/claude/HANDOVER_SOCIAL.md): Study Buddy, Study Notes,
  /// Study Desk, Following. The server checks the same switches again.
  final bool socialBuddy, socialNotes, socialDesk, socialFollow;

  /// Notes that others can see: Public, the feed, the Home shelf (SQL 210).
  /// Off = every note is private and nothing on screen speaks about public.
  final bool socialNotesPublic;

  /// The number of followers may be shown (never who they are).
  final bool showFollowerCount;

  /// Silent micro-clips inside lessons (lib/data/clips). Off = no request
  /// and nothing on screen.
  final bool lessonClips;

  /// Google Play's rating sheet may be called after a win (SQL 223).
  final bool reviewPrompt;

  /// Practice and exam papers of the V2-only subjects (3009, 3015-3020, LP).
  /// ON by itself; only app_config `v2_practice_exams` = false hides them.
  final bool v2Practice;
}

/// true, or a list that contains [userId] or its fingerprint
/// `sha256:<hex of the lowercase id>`. app_config goes to EVERY phone, so
/// the server stores fingerprints, never raw user ids.
bool flagOn(Object? value, String? userId) {
  if (value == true) return true;
  if (value is! List || userId == null) return false;
  final id = userId.toLowerCase();
  return value.contains(id) || value.contains(fingerprint(id));
}

/// `sha256:<hex>` of the lowercase user id (what app_config stores).
String fingerprint(String userId) =>
    'sha256:${sha256.convert(utf8.encode(userId.toLowerCase()))}';

/// Debug-only override (null = follow the server).
final phase2DebugOverrideProvider =
    NotifierProvider<Phase2DebugOverride, Phase2Flags?>(
      Phase2DebugOverride.new,
    );

class Phase2DebugOverride extends Notifier<Phase2Flags?> {
  @override
  Phase2Flags? build() => null;

  void set(Phase2Flags? flags) {
    if (kDebugMode) state = flags;
  }
}

final phase2FlagsProvider = Provider<Phase2Flags>((ref) {
  final forced = kDebugMode ? ref.watch(phase2DebugOverrideProvider) : null;
  if (forced != null) return forced;
  return Phase2Flags.fromConfig(
    ref.watch(catalogValueProvider)?.config,
    ref.watch(authControllerProvider).userId,
  );
});
