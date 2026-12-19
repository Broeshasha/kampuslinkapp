import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/brain/brain_nightly_view.dart';

void main() {
  test('nightly view: not available when the call failed or not admin', () {
    expect(nightlyReportLines(null).single, startsWith('not available (SQL 173'));
    expect(nightlyReportLines({'ok': false, 'error': 'not_admin'}).single, 'not available (not_admin)');
  });

  test('nightly view: line, models, counts and runs; no ids', () {
    final lines = nightlyReportLines({
      'ok': true,
      'line': 'Brain night: 4 models shadow, 0 live, 0 undo, 3 students',
      'stage4_models': {'fsrs': 'shadow', 'bandit': 'shadow', 'dropout': 'shadow', 'calibration': 'shadow'},
      'params_rows': 0,
      'hint_rows': 2,
      'runs': [
        {
          'night': '2027-01-10',
          'line': {'students': 3},
          'models': {
            'fsrs': {'state': 'shadow', 'streak': 2},
            'bandit': {'state': 'shadow', 'streak': 0},
          },
          'undo': {'fired': true, 'why': 'success_drop'},
        },
      ],
    });
    expect(lines.first, 'Brain night: 4 models shadow, 0 live, 0 undo, 3 students');
    expect(lines[1], 'models: bandit shadow, calibration shadow, dropout shadow, fsrs shadow');
    expect(lines[2], 'students with personal params: 0, with a push hint: 2');
    expect(lines[3], 'last 1 nights (newest first):');
    expect(lines[4], '  2027-01-10: 3 students | bandit shadow, fsrs shadow (won 2 nights) | UNDO (success_drop)');
  });

  test('nightly view: no run yet', () {
    final lines = nightlyReportLines({'ok': true, 'line': 'Brain night: no run yet', 'runs': []});
    expect(lines.first, 'Brain night: no run yet');
    expect(lines[1], 'models: not set');
  });
}
