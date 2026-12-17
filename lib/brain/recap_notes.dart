// Brain V1 stage 2: fair-game recap (spec 14) and "knows me" notes (spec 15).
// Pure Dart port of tools/brain/brain_plan.py. Vectors: tools/brain/vectors/daily5.json.
import 'elo.dart';
import 'skill_levels.dart';

class RecapAnswer {
  const RecapAnswer({this.skill, required this.correct});
  final String? skill;
  final bool correct;
}

class Recap {
  const Recap({required this.right, required this.total, this.skill});
  final int right;
  final int total;
  final String? skill;
  Map<String, Object?> toJson() => {'key': 'recap', 'right': right, 'total': total, 'skill': skill};
}

/// One kind line right after Night Battle / a challenge. skill = the most-missed skill that the plan will
/// really pick (learning / getting there after the half-weight update); ties: [skillOrder], then id.
Recap recapLine(List<RecapAnswer> answers, Map<String, SkillRating> statesAfter, [List<String>? skillOrder]) {
  var right = 0;
  final miss = <String, int>{};
  for (final a in answers) {
    if (a.correct) right++;
    if (!a.correct && a.skill != null) miss[a.skill!] = (miss[a.skill!] ?? 0) + 1;
  }
  final orderList = skillOrder ?? (miss.keys.toList()..sort());
  final order = {for (var i = 0; i < orderList.length; i++) orderList[i]: i};
  final keys = miss.keys.toList()
    ..sort((a, b) {
      final c = miss[b]!.compareTo(miss[a]!);
      if (c != 0) return c;
      final d = (order[a] ?? (1 << 30)).compareTo(order[b] ?? (1 << 30));
      return d != 0 ? d : a.compareTo(b);
    });
  String? skill;
  for (final s in keys) {
    final lv = levelOf(statesAfter[s]);
    if (lv == SkillLevel.learning || lv == SkillLevel.gettingThere) {
      skill = s;
      break;
    }
  }
  return Recap(right: right, total: answers.length, skill: skill);
}

const List<String> noteKeys = ['skill_solid', 'mistake_gone', 'plan_for_stream'];

class NoteLog {
  const NoteLog(this.day, this.key, this.param);
  final int day;
  final String key;
  final String? param;
  List<Object?> toJson() => [day, key, param];
  factory NoteLog.fromJson(List<dynamic> j) => NoteLog((j[0] as num).toInt(), j[1] as String, j[2] as String?);
}

class McHistory {
  const McHistory({this.seen = const [], this.rightSince = 0});
  final List<int> seen;
  final int rightSince;
  Map<String, Object?> toJson() => {'seen': seen, 'right_since': rightSince};
  factory McHistory.fromJson(Map<String, dynamic> j) => McHistory(
        seen: [for (final d in (j['seen'] as List? ?? const [])) (d as num).toInt()],
        rightSince: (j['right_since'] as num?)?.toInt() ?? 0,
      );
}

/// At most one note a day, never during a struggle. Returns (key, param) or null.
({String key, String? param})? pickNote(
  int today, {
  required List<NoteLog> notesLog,
  Iterable<String> solidToday = const [],
  Map<String, McHistory> mcHistory = const {},
  bool struggling = false,
  String? stream,
}) {
  if (struggling || notesLog.any((l) => l.day == today)) return null;
  for (final s in solidToday) {
    if (!notesLog.any((l) => l.key == 'skill_solid' && l.param == s)) return (key: 'skill_solid', param: s);
  }
  final mcs = mcHistory.keys.toList()..sort();
  for (final mc in mcs) {
    final h = mcHistory[mc]!;
    if (h.seen.length >= 2 &&
        today - h.seen.reduce((a, b) => a > b ? a : b) >= 7 &&
        h.rightSince >= 3 &&
        !notesLog.any((l) => l.key == 'mistake_gone' && l.param == mc)) {
      return (key: 'mistake_gone', param: mc);
    }
  }
  if (stream != null && !notesLog.any((l) => l.key == 'plan_for_stream' && today - l.day < 7)) {
    return (key: 'plan_for_stream', param: stream);
  }
  return null;
}
