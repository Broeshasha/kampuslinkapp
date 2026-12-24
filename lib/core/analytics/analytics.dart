import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';

/// P1-ANALYTICS: growth numbers, privacy-safe (BAC_LAUNCH_PLAN 0.4).
/// Rules: never setUserId; never names, emails, usernames, free text or the
/// wilaya of one student. User properties only: track, stream, year, ui_lang.
/// Advertising ID, SSAID and ad personalization are off in AndroidManifest.
/// Never throws, never blocks: no Firebase (web, tests, init failed) = no-op.
class Analytics {
  Analytics._();

  /// The only events the app may send.
  static const events = {
    'spot_tap', // Home spotlight slide tapped (type code only)
    // 6 Dec: logged by the app but missing here = dropped in release, assert in debug
    'challenge_opened',
    'combo',
    'install_from_link',
    'onboarding_other_streams',
    'reminder_time_set',
    'reward_shown',
    'room_finished',
    'room_joined',
    'spotlight_tap',
    'waitlist_join',
    'onboarding_start',
    'onboarding_complete',
    'module_download_complete',
    'lesson_complete',
    'quiz_complete',
    'cards_session',
    'exam_complete',
    'streak_day',
    'shop_buy',
    'duel_start',
    'duel_finish',
    'push_open',
    // Notifications V2: the permission sheet at a moment (reason + answer codes)
    'notif_ask',
    'prompt',
    // Founder dashboard (18 Nov): funnel, features, quality. Codes/numbers only.
    'onboarding_step',
    // 1.5.0 onboarding (no ids, no names)
    'username_set',
    'username_reroll',
    'first_match_started',
    'first_match_finished',
    'first_match_skipped',
    'reminder_prompt',
    // exact reminders + Night Battle (codes / times only)
    'reminder_scheduled',
    'reminder_fired',
    'nb_joined',
    // study buddy + notes (no ids, no names)
    'buddy_accept',
    'buddy_alerts',
    'buddy_block',
    'buddy_code_made',
    'buddy_code_shared',
    'buddy_invite_open',
    'buddy_leave',
    'buddy_moment',
    'buddy_nudge',
    'desk_opened',
    'desk_posted',
    'desk_reaction',
    'note_opened',
    'note_posted',
    'note_refused',
    'note_reaction',
    'social_follow',
    'social_report', 'social_rules_ok',
    'social_block',
    // guest mode (no ids)
    'guest_created',
    'guest_failed', // param code only (e.g. cf_timeout, captcha_failed)
    // core loop (numbers only)
    'daily5_started',
    'daily5_finished',
    'milestone_celebrated',
    // channels (no ids)
    'channel_join',
    'channel_poll_answer',
    // challenge a friend (numbers only)
    'challenge_started',
    'challenge_created',
    'challenge_shared',
    'challenge_played',
    // unlock as you go (numbers only)
    'stage_reached',
    'guest_linked',
    'games_notify_me',
    'guest_link_taken',
    'guest_signout_warned',
    'mission_done',
    'week_goal_reached',
    'week_freeze_used',
    'exam_start',
    'exam_quit',
    'answer_reveal',
    'content_fallback',
    'sync_error',
    // Night Battle (numbers / codes only)
    'nb_lobby_view',
    'nb_answer',
    'nb_reaction_sent',
    'nb_game_end',
    'nb_replay_started',
    // games (numbers / short codes only)
    'level_started',
    'level_finished',
    'level_up',
    'mode_played',
    'episode_cards_opened',
    'episode_game_played',
    'reaction_sent',
    // 9 Dec (phone session): Home v2 + Play tab (kind code / module id only)
    'home_item',
    'play_quick_match',
  };

  static const userProps = {'track', 'stream', 'year', 'ui_lang'};

  static FirebaseAnalytics? get _fa {
    // Web too (Firebase web app configured at build time); no app -> off.
    try {
      return Firebase.apps.isEmpty ? null : FirebaseAnalytics.instance;
    } catch (_) {
      return null;
    }
  }

  /// Logs [name] (must be in [events]) with numbers / short codes only.
  static Future<void> log(String name, [Map<String, Object>? params]) async {
    assert(events.contains(name), 'unknown analytics event $name');
    final fa = _fa;
    if (fa == null || !events.contains(name)) return;
    try {
      await fa.logEvent(name: name, parameters: params);
    } catch (_) {
      // Analytics must never break the app.
    }
  }

  static String? _lastScreen;

  /// One screen view per screen change (Firebase then shows the screens
  /// used and the time spent on each). [name] is a fixed code, never text.
  static Future<void> screen(String name) async {
    if (name == _lastScreen) return;
    _lastScreen = name;
    final fa = _fa;
    if (fa == null) return;
    try {
      await fa.logScreenView(screenName: name, screenClass: name);
    } catch (_) {
      // never fatal
    }
  }

  /// Screen code for a router location (ids dropped: /modules/12/lesson/3
  /// -> "lesson"). null = do not log (splash).
  static String? screenFor(String path) {
    final p = path.split('?').first;
    if (p == '/splash' || p.isEmpty) return null;
    if (p.startsWith('/onboarding')) return 'onboarding';
    if (p.startsWith('/home')) return 'home';
    if (p.startsWith('/reels')) return 'reels';
    if (p == '/play') return 'play';
    // never the code or the nickname of the address
    if (p.startsWith('/buddies') || p.startsWith('/b/')) return 'buddy';
    if (p.startsWith('/notes')) return 'notes';
    if (p.startsWith('/desk')) return 'desk';
    if (p.startsWith('/u/')) return 'student_page';
    if (p.startsWith('/review')) return 'review_session';
    if (p.startsWith('/case/')) return 'case_set';
    if (p.startsWith('/preview')) return 'preview';
    if (p.startsWith('/doctor')) return 'admin';
    if (p.startsWith('/modules')) {
      if (p.endsWith('/quiz')) return 'quiz';
      if (p.contains('/lesson/')) return 'lesson';
      if (p.endsWith('/practice')) return 'practice_list';
      if (p.endsWith('/exams')) return 'exam_list';
      if (p.endsWith('/chat')) return 'module_chat';
      return p.split('/').where((s) => s.isNotEmpty).length >= 2
          ? 'module'
          : 'modules';
    }
    if (p.startsWith('/profile')) {
      final rest = p.substring('/profile'.length).replaceAll('/', '');
      return switch (rest) {
        '' => 'profile',
        'saved' || 'downloads' || 'reminders' || 'notifications' || 'studies' => 'profile_$rest',
        _ => 'admin',
      };
    }
    return 'other';
  }

  /// Sets the allowed user properties (null values are skipped).
  static Future<void> setUser({
    String? track,
    String? stream,
    String? year,
    String? uiLang,
  }) async {
    final fa = _fa;
    if (fa == null) return;
    final props = {
      'track': track,
      'stream': stream,
      'year': year,
      'ui_lang': uiLang,
    };
    try {
      for (final e in props.entries) {
        final v = e.value;
        if (v != null && v.isNotEmpty) {
          await fa.setUserProperty(name: e.key, value: v);
        }
      }
    } catch (_) {
      // never fatal
    }
  }

  /// Score bucket (0-49, 50-79, 80-100) instead of exact numbers.
  static String scoreBucket(int score) => score >= 80
      ? '80_100'
      : score >= 50
      ? '50_79'
      : '0_49';
}
