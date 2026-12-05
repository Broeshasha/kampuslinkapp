import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/analytics/analytics.dart';

void main() {
  test('screen codes never carry ids', () {
    expect(Analytics.screenFor('/home'), 'home');
    expect(Analytics.screenFor('/modules'), 'modules');
    expect(Analytics.screenFor('/modules/3004'), 'module');
    expect(Analytics.screenFor('/modules/3004/lesson/550'), 'lesson');
    expect(Analytics.screenFor('/modules/3004/lesson/550/quiz'), 'quiz');
    expect(Analytics.screenFor('/modules/3004/exams'), 'exam_list');
    expect(Analytics.screenFor('/modules/3004/practice'), 'practice_list');
    expect(Analytics.screenFor('/profile'), 'profile');
    expect(Analytics.screenFor('/profile/reminders'), 'profile_reminders');
    expect(Analytics.screenFor('/profile/math-audit'), 'admin');
    expect(Analytics.screenFor('/splash'), isNull);
  });

  test('every logged event is allowed', () {
    for (final e in [
      'onboarding_step', 'mission_done', 'week_goal_reached', 'week_freeze_used',
      'exam_start', 'exam_quit', 'answer_reveal', 'content_fallback', 'sync_error', 'push_open',
    ]) {
      expect(Analytics.events, contains(e));
    }
  });
}
