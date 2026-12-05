// Night Battle screens for the responsive check and the founder screenshots. SAMPLE data for the pictures:
// made-up usernames (no real names), sample scores, a sample question (Arabic + LaTeX). The app shows only
// what kl-live sends.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:kampuslink/features/night_battle/nb_game_page.dart';
import 'package:kampuslink/features/night_battle/nb_home_card.dart';
import 'package:kampuslink/features/night_battle/nb_lobby_page.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_reminder_pref.dart';
import 'package:kampuslink/features/night_battle/nb_replay_page.dart';
import 'package:kampuslink/features/night_battle/nb_report_page.dart';
import 'package:kampuslink/features/night_battle/nb_session.dart';
import 'package:kampuslink/features/night_battle/nb_socket.dart';
import 'package:kampuslink/features/night_battle/nb_widgets.dart';

/// Thursday 17 Dec 2026 18:00 Algiers; the game at 20:30.
final nbNow = DateTime.utc(2026, 12, 17, 17);
final nbStart = DateTime.utc(2026, 12, 17, 19, 30);
final _server = DateTime.utc(2026, 12, 17, 19, 40).millisecondsSinceEpoch;

NbGame nbGame({bool bacNight = true, String subject = 'mixed', DateTime? at}) => NbGame(
  id: 'nb-2026-12-17-se',
  streams: const ['se'],
  subject: subject,
  startsAt: at ?? nbStart,
  n: 20,
  bacNight: bacNight,
);

final nbYesterday = NbGame(
  id: 'nb-2026-12-16-se',
  streams: const ['se'],
  subject: 'chemistry',
  startsAt: nbStart.subtract(const Duration(days: 1)),
  n: 15,
);

const _qText = r'احسب نهاية الدالة \(f(x)=\frac{2x+1}{x-3}\) عندما يؤول \(x\) إلى \(+\infty\)';
const _opts = [r'\(2\)', r'\(0\)', r'\(+\infty\)', r'\(-\frac{1}{3}\)'];

Map<String, Object?> _q({String round = 'bac', int? bac = 2019, int open = -2000}) => {
  't': 'q', 'i': 7, 'n': 20, 'round': round, 'kind': 'concept', 'text': _qText, 'opts': _opts,
  'read_ms': 4000, 'ans_ms': 15000, 't_open': _server + open, 'bac': bac,
};

class _NoSocket implements NbSocket {
  @override
  Stream<String> get messages => const Stream.empty();
  @override
  void send(String text) {}
  @override
  int? get closeCode => null;
  @override
  Future<void> close() async {}
}

/// A session put in a state by server messages (never connected).
NbSession nbSessionWith(List<Map<String, Object?>> msgs, {int? answer, List<Object?> figs = const []}) {
  final s = NbSession(
    gameId: 'nb-2026-12-17-se',
    connect: (_) async => _NoSocket(),
    token: () => 'tok',
    userId: 'user-1234',
    now: () => DateTime.fromMillisecondsSinceEpoch(_server, isUtc: true),
  );
  // ignore: invalid_use_of_visible_for_testing_member
  s.handle(jsonEncode({'v': 1, 't': 'hello', 'clock': _server, 'starts': _server - 600000, 'subject': 'mixed', 'n': 20,
    'figs': figs}));
  for (final m in msgs) {
    // ignore: invalid_use_of_visible_for_testing_member
    s.handle(jsonEncode({'v': 1, ...m}));
    if (answer != null && m['t'] == 'q') s.answer(answer);
  }
  return s;
}

const _names = ['swift_comet42', 'calm_prism07', 'bold_atom11', 'quiet_orbit19', 'bright_vector03'];

final _top50 = [
  for (var k = 0; k < 12; k++) {'r': k + 1, 'n': _names[k % 5] + (k >= 5 ? '_$k' : ''), 'a': null, 's': 3200 - k * 90},
];

final nbEndMsg = <String, Object?>{
  't': 'end', 'n': 412, 'podium': _top50.take(3).toList(), 'top50': _top50,
  'wilayas': [
    {'w': 16, 'avg': 2410, 'n': 38}, {'w': 31, 'avg': 2290, 'n': 25}, {'w': 25, 'avg': 2205, 'n': 19},
    {'w': 19, 'avg': 2150, 'n': 14}, {'w': 9, 'avg': 2080, 'n': 11},
  ],
  'me': {'rank': 37, 'score': 2140, 'pct': 91, 'correct': 15, 'golden': true,
    'rounds': {'warmup': 720, 'bac': 980, 'final': 0, 'golden': 440}, 'league': 102},
};

/// Bac Night, 4th, fewer than 50 players: no count anywhere.
final nbEndTop10 = <String, Object?>{
  ...nbEndMsg,
  'n': null,
  'wilayas': const [],
  'me': {'rank': 4, 'score': 2950, 'pct': 90, 'correct': 18, 'golden': true,
    'rounds': {'warmup': 800, 'bac': 1150, 'final': 600, 'golden': 400}, 'league': 92},
};

const _svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 360 220'>"
    "<rect width='360' height='220' rx='12' fill='{{bg}}'/>"
    "<line x1='40' y1='180' x2='320' y2='180' stroke='{{muted}}' stroke-width='2'/>"
    "<line x1='60' y1='200' x2='60' y2='20' stroke='{{muted}}' stroke-width='2'/>"
    "<polyline points='60,170 120,140 180,90 240,70 300,62' fill='none' stroke='{{accent}}' stroke-width='4'/>"
    "<text x='300' y='50' font-size='16' fill='{{fg}}'>f</text></svg>";

final nbFigQuestion = <String, Object?>{
  't': 'q', 'i': 2, 'n': 20, 'round': 'warmup', 'kind': 'recall',
  'text': r'من خلال المنحنى، ما هي نهاية الدالة \(f\) عند \(+\infty\)؟',
  'opts': [r'\(2\)', r'\(+\infty\)', r'\(0\)'], 'read_ms': 4000, 'ans_ms': 15000, 't_open': _server - 2000, 'bac': null,
};
final nbFigs = [
  {'i': 2, 'fig': {'asset': {'svg': _svg, 'height': 220, 'alt': {'ar': 'منحنى الدالة f', 'en': 'graph of f'}}}},
];

final nbReport = NbReport(played: true, rank: 37, score: 2140, correct: 15, n: 412, golden: true, missed: [
  const NbSolved(round: 'bac', text: _qText, opts: _opts, correct: 0, bac: 2019,
      sol: r'نقسم البسط والمقام على \(x\): \(\lim f(x)=\frac{2}{1}=2\)'),
  const NbSolved(round: 'final', text: r'ما هو مشتق الدالة \(g(x)=e^{2x}\)؟', opts: [r'\(e^{2x}\)', r'\(2e^{2x}\)',
      r'\(2xe^{x}\)', r'\(e^{x}\)'], correct: 1, sol: r"\((e^{u})'=u'e^{u}\) مع \(u=2x\)"),
]);

final nbReplay = NbReplay(subject: 'chemistry', replayUntil: nbStart, questions: [
  const NbSolved(round: 'warmup', kind: 'recall', text: r'ما هي وحدة كمية المادة؟',
      opts: ['المول', 'الغرام', 'اللتر', 'الجول'], correct: 0, sol: 'وحدة كمية المادة هي المول (mol).', readMs: 3000,
      ansMs: 10000),
]);

/// name -> (build(lang), page?, frames to wait)
final nbScreens = <String, (Widget Function(String lang), bool, int)>{
  'nb_home_card': ((_) => NbHomeCardView(game: nbGame(), now: () => nbNow), false, 4),
  'nb_home_card_replay': ((_) => NbHomeCardView(replay: nbYesterday, now: () => nbNow), false, 4),
  'nb_lobby': (
    (_) => NbLobbyView(
      tonight: NbTonight(status: NbStatus.game, game: nbGame(), replay: nbYesterday, day: '2026-12-17'),
      now: nbNow,
      remind: const NbReminderPrefs(tonightDays: {'2026-12-17'}),
    ),
    false,
    4,
  ),
  'nb_lobby_open': (
    (_) => NbLobbyView(
      tonight: NbTonight(status: NbStatus.game, game: nbGame(bacNight: false, subject: 'physics',
          at: nbNow.add(const Duration(minutes: 6))), day: '2026-12-17'),
      now: nbNow,
      remind: const NbReminderPrefs(everyNight: true),
    ),
    false,
    4,
  ),
  'nb_lobby_friday': (
    (_) => NbLobbyView(tonight: NbTonight(status: NbStatus.friday, replay: nbYesterday), now: nbNow,
        remind: const NbReminderPrefs()),
    false,
    4,
  ),
  'nb_game_lobby': ((_) => NbGameView(session: nbSessionWith([
    {'t': 'lobby', 'n': 186, 'starts': _server + 272000},
  ]), bacNight: true), true, 4),
  'nb_round_bac': ((_) => NbGameView(session: nbSessionWith([{'t': 'round', 'name': 'bac', 'mult': 1}])), true, 6),
  'nb_round_golden': ((_) => NbGameView(session: nbSessionWith([{'t': 'round', 'name': 'golden', 'mult': 3}])),
      true, 6),
  'nb_question_read': ((_) => NbGameView(session: nbSessionWith([_q(open: 3000)])), true, 4),
  'nb_question': ((_) => NbGameView(session: nbSessionWith([_q()])), true, 4),
  'nb_question_core': ((_) => NbGameView(session: nbSessionWith([_q(round: 'core', bac: null)])), true, 4),
  'nb_locked': ((_) => NbGameView(session: nbSessionWith([_q()], answer: 0)), true, 4),
  'nb_reveal': (
    (_) => NbGameView(session: nbSessionWith([
      _q(),
      {'t': 'reveal', 'i': 7, 'correct': 0, 'dist': [41, 18, 33, 8], 'right': 41, 'n': 412,
        'me': [1, 168, 1460, 37, 5, 4, 48, 'quiet_orbit19', 12, 'bold_atom11', 7]},
    ], answer: 0)),
    true,
    8,
  ),
  'nb_ranks': (
    (_) => NbGameView(session: nbSessionWith([
      _q(),
      {'t': 'reveal', 'i': 7, 'correct': 0, 'dist': [41, 18, 33, 8], 'right': 41, 'n': 412,
        'me': [1, 168, 1460, 37, 5, 4, 48, 'quiet_orbit19', 12, 'bold_atom11', 7]},
      {'t': 'top', 'i': 7, 'top10': [
        for (var k = 0; k < 10; k++) {'n': _names[k % 5] + (k >= 5 ? '_$k' : ''), 'a': null, 's': 1900 - k * 30},
      ], 'n': 412, 't10': 1630},
    ])),
    true,
    4,
  ),
  'nb_results': ((_) => NbGameView(session: nbSessionWith([nbEndMsg]), bacNight: true, onReport: () {}), true, 8),
  'nb_question_fig': ((_) => NbGameView(session: nbSessionWith([nbFigQuestion], figs: nbFigs)), true, 6),
  'nb_results_top10': ((_) => NbGameView(session: nbSessionWith([nbEndTop10]), bacNight: true, onReport: () {}),
      true, 8),
  'nb_report': ((_) => NbReportView(report: nbReport), false, 4),
  'nb_replay': ((_) => Column(children: [const NbReplayBanner(), Expanded(child: NbReplayView(replay: nbReplay))]),
      false, 52),
};
