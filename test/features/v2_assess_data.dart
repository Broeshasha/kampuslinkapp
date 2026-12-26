/// Content V2 practice / exam items as the CDN files carry them (same
/// shape as modules 3009 and 3015-3020), used by tests and screen checks.
library;

import '../data/content_v2_study_test.dart' show v2Lesson, v2ModuleList;

const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 120">'
    '<rect x="20" y="30" width="260" height="60" fill="none" stroke="{{fg}}"/>'
    '<text x="150" y="65" fill="{{accent}}" text-anchor="middle">F = 12 kN</text></svg>';

Map<String, dynamic> v2Figure(String ar, String en, {String drawing = svg}) => {
  'asset': {
    'type': 'svg',
    'svg': drawing,
    'alt': {'ar': ar, 'en': en},
    'width': 300,
    'height': 120,
  },
  'caption': {'ar': ar, 'en': en},
  'description': {'ar': ar, 'en': en},
};

Map<String, dynamic> get v2Table => {
  'caption': {'ar': 'الإحداثيات القائمة', 'en': 'Cartesian coordinates'},
  'columns': [
    {
      'id': 'c0',
      'label': {'ar': 'النقاط', 'en': 'Points'},
    },
    {
      'id': 'c1',
      'label': {'ar': 'X(m)', 'en': 'X(m)'},
    },
    {
      'id': 'c2',
      'label': {'ar': 'Y(m)', 'en': 'Y(m)'},
    },
  ],
  'rows': [
    {
      'id': 'r1',
      'label': {'ar': 'A', 'en': 'A'},
      'cells': [
        {'value': '41.87'},
        {'value': '90.11'},
      ],
    },
  ],
};

Map<String, dynamic> v2Part(
  String id, {
  String? number,
  Object? points,
  Map<String, dynamic>? figure,
}) => {
  'id': id,
  'number': number ?? id,
  'points': ?points,
  'prompt': {
    'ar': 'احسب الجهد الناظمي $id في القضيب \\(N = \\frac{F}{2}\\).',
    'en': 'Compute the normal force $id in the bar \\(N = \\frac{F}{2}\\).',
  },
  'hints': [
    {'ar': 'اكتب معادلة التوازن.', 'en': 'Write the balance equation.'},
  ],
  'solution_steps': [
    {'ar': 'نعزل القضيب.', 'en': 'Isolate the bar.'},
    {'ar': 'نعوّض: \\(N = 6\\) kN.', 'en': 'Replace: \\(N = 6\\) kN.'},
  ],
  'final_answer': {'ar': '\\(N = 6\\) kN', 'en': '\\(N = 6\\) kN'},
  'figure': ?figure,
};

Map<String, dynamic> v2Practice(
  String ref, {
  int position = 1,
  Map<String, dynamic>? body,
}) => {
  'kind': 'practice',
  'ref': ref,
  'v1_id': null,
  'position': position,
  'body': {
    'title': {'ar': 'تمرين القضيب', 'en': 'The bar exercise'},
    'statement': {
      'ar': 'قضيب من الفولاذ يخضع لقوة \\(F = 12\\) kN.',
      'en': 'A steel bar carries a force \\(F = 12\\) kN.',
    },
    'unit_number': 1,
    'difficulty': 2,
    'source': {'type': 'original'},
    'figure': v2Figure('قضيب محمّل', 'Loaded bar'),
    'table': v2Table,
    'parts': [
      v2Part('q1'),
      v2Part('q2', figure: v2Figure('✅ الإجابة النموذجية', '✅ Model answer (official key)')),
    ],
    ...?body,
  },
};

/// One paper out of 20: two exercises, a question document, an extra
/// drawing, a table and an answer key drawing.
Map<String, dynamic> v2Exam(
  String ref, {
  int position = 1,
  String ar = 'بكالوريا 2018 - تقني رياضي (هندسة مدنية) - الموضوع الأول',
  String en = 'Bac 2018 - technical maths (civil engineering) - subject 1',
  Map<String, dynamic>? body,
}) => {
  'kind': 'exam',
  'ref': ref,
  'v1_id': null,
  'position': position,
  'body': {
    'title': {'ar': ar, 'en': en},
    'duration_min': 270,
    'total_points': 20,
    'exercises': [
      {
        'id': 'ex1',
        'number': 1,
        'points': 12,
        'title': {'ar': 'دراسة رافدة معدنية', 'en': 'Study of a steel beam'},
        'statement': {
          'ar': 'رافدة خاضعة لحمولة موزعة \\(q = 5\\) kN/m.',
          'en': 'A beam under a load \\(q = 5\\) kN/m.',
        },
        'figure': v2Figure('الرافدة', 'The beam'),
        'figures_extra': [v2Figure('المقطع العرضي', 'Cross-section')],
        'table': v2Table,
        'parts': [
          v2Part('q1', number: '1أ', points: 6, figure: v2Figure('وثيقة الإجابة 1', 'Answer document 1')),
          {
            ...v2Part('q2', number: '2', points: 6, figure: v2Figure('✅ الإجابة النموذجية', '✅ Model answer')),
            'prompt': {'ar': '2) ارسم منحنى العزم.', 'en': '2) Draw the moment diagram.'},
            'marking': [
              {
                'points': 1.5,
                'criterion': {'ar': 'سلم التنقيط: 4×0.25', 'en': 'Marking scale: 4 × 0.25'},
              },
            ],
          },
        ],
      },
      {
        'id': 'ex2',
        'number': 2,
        'points': 8,
        'title': {'ar': 'رسم الطريق', 'en': 'Road drawing'},
        'statement': {'ar': 'أكمل المظهر الطولي.', 'en': 'Complete the long profile.'},
        'parts': [v2Part('q1', number: '1', points: 8)],
      },
    ],
    ...?body,
  },
};

/// The French subject: French texts; the English ones only describe them.
Map<String, dynamic> frenchPractice(String ref) => {
  'kind': 'practice',
  'ref': ref,
  'v1_id': 2331,
  'position': 1,
  'body': {
    'title': {
      'fr': 'Production écrite (bac 2023, sujet 2) : la consigne reformulée',
      'en': 'Writing (bac 2023, topic 2): reworded instruction',
    },
    'statement': {
      'fr': "Rédigez un texte d'une quinzaine de lignes.",
      'en': 'Text of bac 2023 (exact French text).',
    },
    'unit_number': 1,
    'source': {'type': 'original'},
    'parts': [
      {
        'id': 'a',
        'prompt': {'fr': 'Rédigez votre texte.', 'en': 'Write your text.'},
        'solution_steps': [
          {'fr': 'Annoncez le thème.', 'en': 'State the theme.'},
        ],
        'final_answer': {'fr': 'Texte modèle.', 'en': 'Model text.'},
      },
    ],
  },
};

/// get_my_content_v2 with items; chapters: ref -> items.
class V2Server {
  V2Server(this.module, this.items);
  final int module;
  Map<String, List<Map<String, dynamic>>> items;
  int rev = 1;
  bool down = false;

  /// The "exams" chapter; null = the module has none.
  List<Map<String, dynamic>>? exams;
  bool enabled = true;
  final calls = <String?>[];

  Future<Object?> call(int? m, String? ch) async {
    calls.add(ch);
    if (down) throw Exception('offline');
    if (!enabled) return {'enabled': false};
    if (m == null) {
      var n = 0;
      final list = v2ModuleList(module, rev, [for (final c in items.keys) (c, ++n)]);
      ((list['modules'] as Map)['$module'] as Map)['exams'] = exams != null;
      return list;
    }
    if (ch == 'exams') {
      return {'enabled': true, 'module_id': m, 'rev': rev, 'chapter': ch, 'lessons': const [], 'items': exams};
    }
    final n = items.keys.toList().indexOf(ch!) + 1;
    return {
      'enabled': true,
      'module_id': m,
      'rev': rev,
      'chapter': ch,
      'lessons': [v2Lesson(900 + n, chapter: ch, number: n)],
      'items': items[ch],
      'skills': const [],
    };
  }
}
