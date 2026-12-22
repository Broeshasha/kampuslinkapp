// Demo data for the Eagle Eye tests and screenshots (made-up totals, shaped
// like SQL 186 answers; see backend/sql/local_test/god_demo.json). Not a test file.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/god/god_api.dart';
import 'package:kampuslink/data/god/god_values.dart';
import 'package:kampuslink/data/learning/learning_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeStats extends ServerStatsController {
  FakeStats(this.admin);
  final bool admin;
  @override
  AsyncValue<Map<String, dynamic>?> build() => AsyncData({'is_admin': admin});
}

final demoNow = DateTime.now().toUtc();
String _d(int back) => isoDay(algiersNow(demoNow).subtract(Duration(days: back)));

Map<String, dynamic> demoToday() => {
  'ok': true,
  'day': _d(0),
  'new_today': {'now': 14, 'before': 11, 'trend': 1},
  'active_today': {'now': 212, 'before': 240, 'trend': -1},
  'active_week': {'now': 655, 'before': 610, 'trend': 1},
  'd7': {'cohort': 96, 'came_back': 41, 'pct': 42.7, 'before_cohort': 88, 'before_pct': 39.8, 'trend': 1},
};

Map<String, dynamic> demoDay(int back, {bool snap = false}) => {
  'day': _d(back),
  'computed_at': demoNow.toIso8601String(),
  'data': {
    'v': 1,
    'signups': back % 6 == 0 ? '<10' : 10 + (back * 7) % 13,
    'signups_by_stream': {'se': 8 + back % 5, 'm': '<10', 'ge': '<10'},
    'active': 180 + (back * 13) % 60,
    'daily5': 90 + (back * 5) % 30,
    'nb_players': 30 + (back * 3) % 15,
    'reports': back % 3 == 0 ? 0 : '<10',
    'answers': 2400,
    'success_pct': 61 + (back % 7),
    'app': {
      'seen': 120, 'plan_start': 44, 'plan_done': 29, 'placement': '<10', 'offline_prep': 12,
      'solid_students': 20, 'solid_total': 57, 'reels_students': 35, 'reels_cards': 410,
      'challenge_sent': 11, 'challenge_played': '<10',
    },
    'notif': {'study': {'sent': 300, 'opened': 90, 'studied_2h': 41, 'failed': '<10'}},
    if (snap)
      'snapshot': {
        'retention': [
          {'week': _d(7), 'signups': 96, 'd1': 55.2, 'd7': 42.7, 'd30': null},
          {'week': _d(14), 'signups': 88, 'd1': 51.1, 'd7': 39.8, 'd30': null},
          {'week': _d(42), 'signups': 120, 'd1': 49.0, 'd7': 35.0, 'd30': 21.7},
        ],
        'versions_7d': {'21': 120},
        'older_app_7d': 535,
        'struggle': [
          {'module': 'Mathématiques', 'chapter': 'Limites', 'students': 140, 'success': 38.5},
          {'module': 'Physique', 'chapter': 'Dipôle RC', 'students': 96, 'success': 41.0},
          {'module': 'Sciences naturelles', 'chapter': 'Synthèse des protéines', 'students': 77, 'success': 44.2},
        ],
        'wrong_questions': [
          {'module': 'Mathématiques', 'question': 'La limite de (1+1/n)^n quand n tend vers +∞ est…', 'students': 210, 'wrong_pct': 71.4},
          {'module': 'Physique', 'question': 'La constante de temps τ d\'un dipôle RC est…', 'students': 160, 'wrong_pct': 66.0},
        ],
        'top_reported': [
          {'kind': 'set', 'item': '501', 'students': 11, 'reason': 'wrong_answer'},
          {'kind': 'practice', 'item': '601', 'students': '<10', 'reason': 'typo'},
        ],
        'v2_live': {'count': 15, 'modules': ['Mathématiques', 'Physique', 'Philosophie']},
        'notif_7d': {
          'study': {'sent': 2100, 'opened': 610, 'studied_2h': 290, 'failed': 12, 'open_pct': 29.0, 'studied_pct': 13.8},
          'nb': {'sent': 900, 'opened': 300, 'studied_2h': 120, 'failed': 0, 'open_pct': 33.3, 'studied_pct': 13.3},
          'channels': {'sent': 700, 'opened': 140, 'studied_2h': '<10', 'failed': 0, 'open_pct': 20.0, 'studied_pct': null},
        },
        'paused': {'notif_v2_held': ['challenge'], 'push_paused_kinds': null},
      },
  },
};

Map<String, dynamic> demoDays() => {
  'ok': true,
  'today': _d(0),
  'days': [for (var i = 0; i < 30; i++) demoDay(i, snap: i <= 1)],
  'manual': {'play_installs:${isoDay(mondayOf(algiersNow(demoNow)).subtract(const Duration(days: 7)))}': 1240},
  'audit': [
    {'at': demoNow.subtract(const Duration(hours: 3)).toIso8601String(), 'key': 'home_ranker', 'old': 'off', 'new': 'on'},
  ],
};

Map<String, dynamic> demoSystem() => {
  'ok': true,
  'db_bytes': 212 * 1024 * 1024,
  'brain_mode': 'testers',
  'brain_last_run': demoNow.subtract(const Duration(hours: 9)).toIso8601String(),
  'brain_undo': 0,
  'notif_today': {'sent': 310, 'failed': 2, 'planned': 120},
  'nb_last_game': demoNow.subtract(const Duration(hours: 20)).toIso8601String(),
  'god_last_day': _d(1),
  'alerts': [
    {'key': 'tg_poll', 'day': _d(1), 'text': 'Telegram: the 13:00 poll was late. Nothing to do.', 'fixed': true},
    {'key': 'horizon_short', 'day': _d(3), 'text': 'Content is prepared only until next month (should be 60 days ahead).', 'fixed': false},
  ],
};

Map<String, dynamic> demoSwitches() => {
  'ok': true,
  'switches': [
    {'key': 'content_v2_percent', 'values': [0, 1, 5, 10, 25, 50, 75, 100], 'danger': true, 'back': 0, 'value': 0},
    {'key': 'brain_mode', 'values': ['off', 'testers', 'on'], 'danger': true, 'back': 'off', 'value': 'testers'},
    {'key': 'home_ranker', 'values': ['off', 'on'], 'danger': false, 'back': 'off', 'value': 'off'},
    {'key': 'notif_planner', 'values': ['rules_v1', 'shadow', 'brain_v1'], 'danger': false, 'back': 'shadow', 'value': 'shadow'},
    {
      'key': 'stage4_models', 'values': ['all_shadow'], 'danger': false, 'back': 'all_shadow',
      'value': {'fsrs': 'shadow', 'bandit': 'shadow', 'dropout': 'shadow', 'calibration': 'shadow'},
    },
    {'key': 'notif_v2_mode', 'values': ['off', 'on'], 'danger': true, 'back': 'off', 'value': 'on'},
    {'key': 'play_rollout', 'values': [0, 1, 2, 5, 10, 20, 50, 100], 'danger': false, 'back': null, 'value': 20},
  ],
  'nb_server_reminder': false,
};

CdnFacts demoCdn() => CdnFacts(
  heartbeatAt: demoNow.subtract(const Duration(minutes: 25)),
  check: {'day': _d(0), 'ok': true, 'streams': ['se', 'm']},
  daily5Indexes: {
    'se': {'days': {_d(-50): 1}},
    'm': {'days': {_d(-49): 1}},
  },
  nbIndex: {'days': [_d(-20)]},
  telegram: {'days': {_d(0): {'poll': true, 'card': true, 'solution': true}}},
  videos: 'off',
);

/// Records every call; answers from [answers] (name -> answer or a thrown error).
class FakeGod {
  FakeGod({Map<String, Object>? answers})
    : answers = answers ??
          {
            'god_today': demoToday(),
            'god_days': demoDays(),
            'god_system': demoSystem(),
            'god_switches': demoSwitches(),
            'god_journey_admin': demoJourney(),
          };
  final Map<String, Object> answers;
  final calls = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> rpc(String name, [Map<String, dynamic>? p]) async {
    calls.add({'name': name, ...?p});
    final a = answers[name] ?? {'ok': true, 'old': 'off', 'new': p?['p_value']};
    if (a is Exception) throw a;
    return a as Map<String, dynamic>;
  }
}

Future<List<Override>> godOverrides(FakeGod fake, {bool admin = true, CdnFacts? cdn, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  return [
    sharedPrefsProvider.overrideWithValue(p),
    serverStatsProvider.overrideWith(() => FakeStats(admin)),
    godApiProvider.overrideWithValue(GodApi(fake.rpc)),
    godCdnProvider.overrideWith((ref) async => cdn ?? demoCdn()),
  ];
}

/// What god_journey_admin answers (SQL 188), nothing public yet.
Map<String, dynamic> demoJourney() => {
  'ok': true,
  'enabled': false,
  'has_key': false,
  'has_chat': false,
  'start': '2026-12-07',
  'items': [
    {'id': 'weekly_active', 'kind': 'number', 'label': 'Students active this week', 'unit': null, 'public': false},
    {'id': 'nb_players', 'kind': 'number', 'label': 'Night Battle players', 'unit': null, 'public': true},
    {'id': 'decisions', 'kind': 'section', 'label': 'Decisions', 'unit': null, 'public': false},
  ],
  'last_week': {'week_start': '2026-12-14', 'numbers': {'weekly_active': 184, 'nb_players': '<10'}},
  'milestones': [
    {'id': 1, 'metric': 'weekly_active', 'threshold': 100, 'title': '100 students a week', 'reached_on': '2026-12-14'},
  ],
  'decisions': [
    {
      'id': 'q_0123456789', 'week': '2026-12-14', 'source': 'ai', 'question': 'Post the Night Battle clip on Sunday or Monday?',
      'options': ['Sunday', 'Monday'], 'choice': 1, 'why': 'More students online', 'metric': null, 'outcome': null, 'public': false,
    },
  ],
};
