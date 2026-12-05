import 'package:flutter/material.dart' show Color;

import '../tokens.dart';

/// Download state of one unit (chapter) on the phone.
enum UnitDownload { none, downloading, done, failed }

class StudyUnit {
  const StudyUnit({
    required this.index,
    required this.title,
    required this.lessonsTotal,
    this.lessonsDone = 0,
    this.quizScore = 0,
    this.sizeKb = 0,
    this.download = UnitDownload.none,
    this.downloadPct = 0,
    this.cdnAccent,
  });

  /// 1-based unit number.
  final int index;
  final String title;
  final int lessonsTotal, lessonsDone;

  /// 0..1 on the unit's quiz questions; mastered at 0.8+.
  final double quizScore;
  final int sizeKb;
  final UnitDownload download;
  final int downloadPct;
  final String? cdnAccent;

  bool get mastered => quizScore >= 0.8;
  double get progress => lessonsTotal == 0 ? 0 : lessonsDone / lessonsTotal;
  Color accent(FSubject s) => chapterAccent(s, index - 1, cdnAccent: cdnAccent);
}

class StudySubject {
  const StudySubject({
    required this.subject,
    required this.name,
    required this.units,
  });

  final FSubject subject;
  final String name;
  final List<StudyUnit> units;

  int get lessonsTotal => units.fold(0, (a, u) => a + u.lessonsTotal);
  int get lessonsDone => units.fold(0, (a, u) => a + u.lessonsDone);
  int get mastered => units.where((u) => u.mastered).length;
  double get progress => lessonsTotal == 0 ? 0 : lessonsDone / lessonsTotal;
}

class StudyLesson {
  const StudyLesson({
    required this.index,
    required this.title,
    required this.minutes,
    this.done = false,
    this.started = false,
  });

  final int index;
  final String title;
  final int minutes;
  final bool done, started;
}

/// A check question shown between lesson blocks.
class CheckQuestion {
  const CheckQuestion({
    required this.question,
    required this.options,
    required this.correct,
  });

  final String question;
  final List<String> options;
  final int correct;
}

/// "1.2 MB" / "380 KB" (Western digits).
String sizeLabel(int kb) =>
    kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB';

/// Every [every] blocks, the next unused question (never after the last
/// block; questions left over stay for the end-of-lesson quiz).
Map<int, int> checkPlacement(int blocks, int questions, {int every = 3}) {
  final out = <int, int>{};
  var q = 0;
  for (var i = every - 1; i < blocks - 1 && q < questions; i += every) {
    out[i] = q++;
  }
  return out;
}
