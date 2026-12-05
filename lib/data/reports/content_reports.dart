import '../sync/outbox_repository.dart';

/// Contract 11, B4: what a student can report and why.
const reportTargetTypes = {
  'card',
  'question',
  'set',
  'lesson',
  'block',
  'practice',
  'exam',
};
const reportReasons = [
  'wrong_answer',
  'typo',
  'unclear',
  'translation',
  'other',
];

/// "Report a mistake": one outbox op 'content_report' per target (sending
/// again replaces the unsent one; the server keeps one per student and
/// target). Works offline: it leaves with the next sync.
class ContentReports {
  ContentReports(this._outbox);

  static const maxNote = 300;

  final OutboxRepository _outbox;

  Future<void> report({
    required String targetType,
    required String targetId,
    required String reason,
    int? lessonId,
    String? note,
  }) {
    if (!reportTargetTypes.contains(targetType)) {
      throw ArgumentError.value(targetType, 'targetType');
    }
    if (!reportReasons.contains(reason)) {
      throw ArgumentError.value(reason, 'reason');
    }
    if (targetType == 'block' && lessonId == null) {
      throw ArgumentError('a block report needs its lesson_id');
    }
    final text = note?.trim() ?? '';
    return _outbox.enqueue('content_report', {
      'target_type': targetType,
      'target_id': targetId,
      'lesson_id': ?lessonId,
      'reason': reason,
      if (text.isNotEmpty)
        'note': text.length > maxNote ? text.substring(0, maxNote) : text,
    }, replaceKey: 'content_report:$targetType:$targetId');
  }
}

/// What "Report a mistake" sends for a played item (game levels, episode
/// games, Daily 5, first match): the duel pool / Daily 5 id ("q:5302",
/// "c:3733", "s:689:s2") or a lesson question id. A carousel slide is
/// reported on its set, with the slide id in front of the note. null =
/// nothing reportable (the entry is then not shown).
({String type, String id, String? note})? reportTargetOf({
  String? poolId,
  int? questionId,
}) {
  final p = (poolId ?? '').split(':');
  if (p.length >= 2 && int.tryParse(p[1]) != null) {
    switch (p[0]) {
      case 'q':
        return (type: 'question', id: p[1], note: null);
      case 'c':
        return (type: 'card', id: p[1], note: null);
      case 's':
        return (
          type: 'set',
          id: p[1],
          note: p.length > 2 && p[2].isNotEmpty ? 'slide ${p[2]}' : null,
        );
    }
  }
  if (questionId != null) {
    return (type: 'question', id: '$questionId', note: null);
  }
  return null;
}
