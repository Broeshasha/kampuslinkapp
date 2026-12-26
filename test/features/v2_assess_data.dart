/// Content V2 practice / exam items as the CDN files carry them (same
/// shape as modules 3009 and 3015-3020), used by tests and screen checks.
library;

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
