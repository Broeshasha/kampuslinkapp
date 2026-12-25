import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../catalog/catalog.dart' show catalogValueProvider;
import 'core_loop_repository.dart';

/// Today's «تحدي اليوم» on this phone: the answers given so far (shown option
/// index, -1 = time up), and the score once finished. A closed app resumes at
/// the same question; a new day starts clean.
class Daily5Progress {
  const Daily5Progress({
    required this.day,
    this.answers = const [],
    this.done = false,
    this.score = 0,
  });

  factory Daily5Progress.fromJson(Map<String, dynamic> j) => Daily5Progress(
    day: '${j['day'] ?? ''}',
    answers: [
      if (j['answers'] is List)
        for (final a in j['answers'] as List) a is num ? a.toInt() : -1,
    ],
    done: j['done'] == true,
    score: j['score'] is num ? (j['score'] as num).toInt() : 0,
  );

  final String day;
  final List<int> answers;
  final bool done;
  final int score;

  Map<String, dynamic> toJson() => {
    'day': day,
    'answers': answers,
    'done': done,
    'score': score,
  };
}

const daily5ProgressKey = 'daily5_progress';

class Daily5ProgressController extends Notifier<Daily5Progress> {
  String _today() => ref.read(coreLoopRepositoryProvider).algiersDay();

  @override
  Daily5Progress build() {
    final today = _today();
    try {
      final raw = ref.read(sharedPrefsProvider).getString(daily5ProgressKey);
      final v = raw == null ? null : jsonDecode(raw);
      if (v is Map<String, dynamic>) {
        final p = Daily5Progress.fromJson(v);
        if (p.day == today) return p;
      }
    } catch (_) {}
    return Daily5Progress(day: today);
  }

  Future<void> _save(Daily5Progress p) async {
    state = p;
    await ref
        .read(sharedPrefsProvider)
        .setString(daily5ProgressKey, jsonEncode(p.toJson()));
  }

  /// A new day since the screen was built: start clean.
  void checkDay() {
    if (state.day != _today()) state = Daily5Progress(day: _today());
  }

  Future<void> answer(int index, int choice) async {
    checkDay();
    if (state.done || index != state.answers.length) return;
    await _save(
      Daily5Progress(day: state.day, answers: [...state.answers, choice]),
    );
  }

  Future<void> finish(int score) => _save(
    Daily5Progress(
      day: state.day,
      answers: state.answers,
      done: true,
      score: score,
    ),
  );
}

final daily5ProgressProvider =
    NotifierProvider<Daily5ProgressController, Daily5Progress>(
      Daily5ProgressController.new,
    );

/// The student's bac stream for CDN paths ('se', 'm'...); null = not bac.
final bacStreamProvider = Provider<String?>((ref) {
  final me = ref.watch(catalogValueProvider)?.me;
  final s = '${me?['bac_stream'] ?? ''}'.toLowerCase();
  // any stream the server has (it is part of a file path: letters and digits
  // only). One without files yet simply has no Daily 5.
  return RegExp(r'^[a-z0-9_-]{1,16}$').hasMatch(s) ? s : null;
});
