import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/features/assess/exam_step_page.dart';

void main() {
  final paper = ExamPaper.fromMap({
    'id': 1,
    'module_id': 3004,
    'title': 'Mock',
    'duration_min': 210,
    'total_points': 20,
    'exercises': [
      {
        'id': 'ex1',
        'points': 4,
        'statement': 'f(x) = ...',
        'parts': [
          {'id': '1', 'points': 0.5, 'prompt': 'a'},
          {'id': '2', 'points': 3.5, 'prompt': 'b'},
        ],
      },
      {'id': 'ex2', 'points': 16, 'statement': 'whole exercise, no parts'},
    ],
  }, 'en');

  test('one step per part, exercises without parts are one step', () {
    final steps = examSteps(paper);
    expect(steps.length, 3);
    expect(steps[0].key, 'ex1/1');
    expect(steps[2].part, isNull);
    expect(steps[2].points, 16);
  });

  test('time follows points: 0.5 pt ~ 5 min, 3.5 pt ~ 37 min, all = 210 min', () {
    final steps = examSteps(paper);
    expect(stepBudgetSeconds(steps[0], paper), (0.5 / 20 * 210 * 60).round());
    expect(stepBudgetSeconds(steps[1], paper), (3.5 / 20 * 210 * 60).round());
    final sum = steps.map((s) => stepBudgetSeconds(s, paper)).reduce((a, b) => a + b);
    expect(sum, 210 * 60);
  });
}
