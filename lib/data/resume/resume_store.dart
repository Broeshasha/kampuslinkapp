import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;

/// What the resume bar can bring back.
enum ResumeKind { game, lesson, cards }

/// The ONE last unfinished thing (game level, lesson, cards session), kept
/// on the phone only (Home v2 brief B: resume bar above the nav bar). A
/// new start replaces it; finishing it or one tap on «×» removes it.
class ResumeItem {
  const ResumeItem({
    required this.kind,
    required this.moduleId,
    required this.at,
    this.title = '',
    this.lessonId,
    this.chapterRef,
    this.level,
    this.lessons = const [],
    this.index = 0,
  });

  final ResumeKind kind;
  final int moduleId;

  /// Lesson title / world title (already in the student's language), may
  /// be empty: the bar then shows the subject only.
  final String title;

  /// lesson: the lesson.
  final int? lessonId;

  /// game: the world (chapter) and level.
  final String? chapterRef;
  final int? level;

  /// cards: the deck's lessons (empty = the whole subject, or the daily
  /// feed when [moduleId] is 0) and the card the student stopped at.
  final List<int> lessons;
  final int index;
  final DateTime at;

  /// Older than this: not shown any more (nothing stale above the nav).
  static const maxAge = Duration(days: 7);

  bool fresh(DateTime now) => now.difference(at) < maxAge;

  ResumeItem copyWith({int? index, DateTime? at}) => ResumeItem(
    kind: kind,
    moduleId: moduleId,
    title: title,
    lessonId: lessonId,
    chapterRef: chapterRef,
    level: level,
    lessons: lessons,
    index: index ?? this.index,
    at: at ?? this.at,
  );

  /// Same thing (another index / time does not make it different).
  bool sameAs(ResumeItem o) =>
      kind == o.kind &&
      moduleId == o.moduleId &&
      lessonId == o.lessonId &&
      chapterRef == o.chapterRef &&
      level == o.level &&
      _sameList(lessons, o.lessons);

  static bool _sameList(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Map<String, Object?> toJson() => {
    'k': kind.name,
    'm': moduleId,
    if (title.isNotEmpty) 't': title,
    'l': ?lessonId,
    'c': ?chapterRef,
    'lv': ?level,
    if (lessons.isNotEmpty) 'ls': lessons,
    if (index > 0) 'i': index,
    'at': at.millisecondsSinceEpoch,
  };

  static ResumeItem? fromJson(Object? v) {
    if (v is! Map) return null;
    final kind = ResumeKind.values.where((k) => k.name == v['k']).firstOrNull;
    final m = v['m'], at = v['at'];
    if (kind == null || m is! int || at is! int) return null;
    final item = ResumeItem(
      kind: kind,
      moduleId: m,
      title: v['t'] is String ? v['t'] as String : '',
      lessonId: v['l'] is int ? v['l'] as int : null,
      chapterRef: v['c'] is String ? v['c'] as String : null,
      level: v['lv'] is int ? v['lv'] as int : null,
      lessons: [
        for (final x in (v['ls'] is List ? v['ls'] as List : const []))
          if (x is int) x,
      ],
      index: v['i'] is int ? v['i'] as int : 0,
      at: DateTime.fromMillisecondsSinceEpoch(at),
    );
    // a record that cannot be resumed is no record
    return switch (kind) {
      ResumeKind.lesson when item.lessonId == null || m <= 0 => null,
      ResumeKind.game when item.chapterRef == null || m <= 0 => null,
      _ => item,
    };
  }
}

const resumeKey = 'resume_last_v1';

/// The last unfinished item (null = the bar is hidden).
final resumeProvider = NotifierProvider<ResumeController, ResumeItem?>(
  ResumeController.new,
);

class ResumeController extends Notifier<ResumeItem?> {
  /// Tests can move the clock.
  static DateTime Function() now = DateTime.now;

  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);

  @override
  ResumeItem? build() {
    final prefs = ref.watch(sharedPrefsProvider);
    try {
      final item = ResumeItem.fromJson(
        jsonDecode(prefs.getString(resumeKey) ?? 'null'),
      );
      return item != null && item.fresh(now()) ? item : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _save(ResumeItem? item) async {
    state = item;
    if (item == null) {
      await _prefs.remove(resumeKey);
    } else {
      await _prefs.setString(resumeKey, jsonEncode(item.toJson()));
    }
  }

  /// Something started (or the cards moved on): it is the last one now.
  Future<void> started(ResumeItem item) => _save(item.copyWith(at: now()));

  /// The cards session moved to card [index] (only while it is the record).
  Future<void> moved(ResumeItem item, int index) async {
    final s = state;
    if (s == null || !s.sameAs(item) || s.index == index) return;
    await _save(s.copyWith(index: index, at: now()));
  }

  /// [item] was finished: gone from the bar (a newer record stays).
  Future<void> finished(ResumeItem item) async {
    final s = state;
    if (s != null && s.sameAs(item)) await _save(null);
  }

  /// One tap on «×».
  Future<void> dismiss() => _save(null);
}
