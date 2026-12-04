// Fake data for the OLDER screens in responsive_test.dart (lesson reader, module list,
// chapter page, profile, mock exam). Shapes follow the real bundle / exam formats
// (see test/data/lesson_repository_test.dart and test/features/assess_test.dart).
// Not a test file itself (no _test suffix).

import 'package:drift/drift.dart';
import 'package:kampuslink/data/assess/assess_models.dart';
import 'package:kampuslink/data/assess/assess_store.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/learning/progress_repository.dart';
import 'package:kampuslink/data/sync/outbox_repository.dart';

const physicsModule = 3002;
const lessonAr = 501;
const lessonFr = 502;
const examPaperId = 77;

const _svg =
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 240 120'>"
    "<rect width='240' height='120' rx='8' fill='{{bg}}'/>"
    "<line x1='20' y1='100' x2='225' y2='100' stroke='{{muted}}' stroke-width='2'/>"
    "<line x1='20' y1='100' x2='20' y2='10' stroke='{{muted}}' stroke-width='2'/>"
    "<path d='M20 100 Q60 25 120 18 T225 12' fill='none' stroke='{{accent}}' stroke-width='3'/>"
    "<text x='200' y='115' font-size='11' fill='{{fg}}'>t (s)</text>"
    "<text x='26' y='16' font-size='11' fill='{{fg}}'>u_C (V)</text></svg>";

Map<String, dynamic> _table(String lang) {
  final ar = lang == 'ar';
  return {
    'id': 't1',
    'type': 'table',
    'table_number': 1,
    'table_label': ar ? 'الجدول 1' : 'Tableau 1',
    'caption': ar
        ? 'قيم التوتر بين طرفي المكثفة أثناء الشحن'
        : 'Tension aux bornes du condensateur pendant la charge',
    'columns': [
      {'id': 'c0', 'label': ar ? 'الزمن' : 'Temps'},
      {'id': 'c1', 'label': r'\(u_C\) (V)'},
      {'id': 'c2', 'label': ar ? 'النسبة المئوية من E' : 'Pourcentage de E'},
      {'id': 'c3', 'label': ar ? 'ملاحظة' : 'Remarque'},
    ],
    'rows': [
      for (final (t, u, p, n) in [
        (
          r'\(\tau\)',
          '7,59',
          '63 %',
          ar ? 'تعريف ثابت الزمن' : 'définition de la constante de temps',
        ),
        (
          r'\(3\tau\)',
          '11,4',
          '95 %',
          ar ? 'شحن شبه تام' : 'charge presque complète',
        ),
        (
          r'\(5\tau\)',
          '11,9',
          '99 %',
          ar ? 'نعتبر النظام دائماً' : 'régime permanent atteint',
        ),
      ])
        {
          'id': 'r$t',
          'label': t,
          'cells': [
            {'value': u, 'unit': 'V'},
            {'value': p},
            {'value': n},
          ],
        },
    ],
    'footnotes': ar
        ? r'القيم من أجل \(E = 12\) V.'
        : r'Valeurs pour \(E = 12\) V.',
  };
}

List<Map<String, dynamic>> _blocks(String lang) {
  final ar = lang == 'ar';
  return [
    {
      'id': 'h1',
      'type': 'heading',
      'level': 2,
      'content': ar
          ? 'شحن مكثفة عبر ناقل أومي'
          : "Charge d'un condensateur à travers un conducteur ohmique",
    },
    {
      'id': 'p1',
      'type': 'paragraph',
      'content': ar
          ? r'نربط على التسلسل مولداً ذا توتر ثابت \(E\) وناقلاً أومياً مقاومته \(R\) ومكثفة سعتها \(C\) غير مشحونة في البداية. عند غلق القاطعة في اللحظة \(t = 0\) يمر تيار كهربائي شدته \(i(t)\) وتبدأ المكثفة في الشحن تدريجياً، ويزداد التوتر \(u_C(t)\) بين طرفيها حتى يبلغ قيمة التوتر \(E\) للمولد. حسب قانون جمع التوترات نكتب \(u_R + u_C = E\) مع \(u_R = R\,i\) و \(i = C\,\frac{du_C}{dt}\).'
          : r"On branche en série un générateur de tension constante \(E\), un conducteur ohmique de résistance \(R\) et un condensateur de capacité \(C\) initialement déchargé. À la fermeture de l'interrupteur à l'instant \(t = 0\), un courant d'intensité \(i(t)\) circule et le condensateur se charge progressivement : la tension \(u_C(t)\) à ses bornes augmente jusqu'à la valeur \(E\). D'après la loi d'additivité des tensions, \(u_R + u_C = E\) avec \(u_R = R\,i\) et \(i = C\,\frac{du_C}{dt}\).",
    },
    {
      'id': 'd1',
      'type': 'definition',
      'content': ar
          ? r'ثابت الزمن \(\tau = RC\) هو المدة اللازمة لبلوغ التوتر بين طرفي المكثفة \(63\%\) من قيمته العظمى، ووحدته الثانية \(\mathrm{s}\).'
          : r"La constante de temps \(\tau = RC\) est la durée au bout de laquelle la tension aux bornes du condensateur atteint \(63\%\) de sa valeur maximale ; elle s'exprime en secondes.",
      'highlights': [
        {'text': ar ? 'ثابت الزمن' : 'constante de temps', 'kind': 'term'},
      ],
    },
    {
      'id': 'eq1',
      'type': 'equation',
      'latex': r'\frac{du_C}{dt} + \frac{1}{RC}\,u_C = \frac{E}{RC}',
      'display': true,
      'number': 1,
    },
    {
      'id': 'eq2',
      'type': 'equation',
      'latex': r'u_C(t) = E\left(1 - e^{-\frac{t}{\tau}}\right) \quad\text{avec}\quad \tau = RC = 2{,}2\times10^{3}\,\Omega \times 4{,}7\times10^{-6}\,\mathrm{F} \approx 1{,}03\times10^{-2}\,\mathrm{s}',
      'display': true,
      'number': 2,
    },
    {
      'id': 'p2',
      'type': 'paragraph',
      'content': ar
          ? r'بالتعويض نجد شدة التيار \(i(t) = \frac{E}{R}\,e^{-\frac{t}{RC}} = \frac{12}{2{,}2\times10^{3}}\,e^{-\frac{t}{1{,}03\times10^{-2}}}\) وهي تتناقص أسياً مع الزمن، بينما الطاقة المخزنة في المكثفة تساوي في النظام الدائم \(\mathcal{E}_C = \frac{1}{2}\,C\,E^{2}\).'
          : r"En remplaçant, l'intensité vaut \(i(t) = \frac{E}{R}\,e^{-\frac{t}{RC}} = \frac{12}{2{,}2\times10^{3}}\,e^{-\frac{t}{1{,}03\times10^{-2}}}\) : elle décroît exponentiellement, tandis que l'énergie stockée en régime permanent vaut \(\mathcal{E}_C = \frac{1}{2}\,C\,E^{2}\).",
    },
    _table(lang),
    {
      'id': 'f1',
      'type': 'figure',
      'figure_number': 1,
      'caption': ar
          ? r'منحنى تطور التوتر \(u_C(t)\) أثناء الشحن'
          : r'Évolution de la tension \(u_C(t)\) pendant la charge',
      'description': ar
          ? 'يرتفع المنحنى بسرعة ثم يقترب من الخط المقارب الأفقي u = E.'
          : "La courbe monte vite puis s'approche de l'asymptote horizontale u = E.",
      'asset': {
        'type': 'svg',
        'svg': _svg,
        'alt': ar ? 'منحنى الشحن' : 'Courbe de charge',
      },
    },
    {
      'id': 'b1',
      'type': 'bullet_list',
      'items': [
        {
          'content': ar
              ? r'في اللحظة \(t = 0\): \(u_C = 0\) و \(i = \frac{E}{R}\)'
              : r'À \(t = 0\) : \(u_C = 0\) et \(i = \frac{E}{R}\)',
        },
        {
          'content': ar
              ? r'في النظام الدائم: \(u_C = E\) و \(i = 0\)'
              : r'En régime permanent : \(u_C = E\) et \(i = 0\)',
        },
        {
          'content': ar ? 'كلما كبر ثابت الزمن كان الشحن أبطأ' : 'Plus la constante de temps est grande, plus la charge est lente',
        },
      ],
    },
    {
      'id': 'n1',
      'type': 'note',
      'note_kind': 'exam_tip',
      'content': ar
          ? r'في البكالوريا يطلب غالباً تعيين \(\tau\) بيانياً: نرسم المماس للمنحنى عند \(t = 0\) فيقطع الخط المقارب \(u = E\) في اللحظة \(t = \tau\).'
          : r"Au bac, on demande souvent de déterminer \(\tau\) graphiquement : la tangente à l'origine coupe l'asymptote \(u = E\) à l'instant \(t = \tau\).",
    },
    {
      'id': 'e1',
      'type': 'example',
      'content': ar
          ? r'مثال: من أجل \(R = 10\,\mathrm{k\Omega}\) و \(C = 100\,\mu\mathrm{F}\) نجد \(\tau = 10^{4}\times10^{-4} = 1\,\mathrm{s}\) ومنه مدة الشحن العملية \(5\tau = 5\,\mathrm{s}\).'
          : r'Exemple : pour \(R = 10\,\mathrm{k\Omega}\) et \(C = 100\,\mu\mathrm{F}\), \(\tau = 10^{4}\times10^{-4} = 1\,\mathrm{s}\), donc la durée pratique de charge est \(5\tau = 5\,\mathrm{s}\).',
    },
  ];
}

Map<String, dynamic> _lesson(
  int id,
  int position,
  String lang, {
  int unit = 1,
  String? title,
}) => {
  'id': id,
  'position': position,
  'source_lang': lang,
  'unit': {
    'ref': 'ch$unit',
    'number': unit,
    'title': {
      'ar': unit == 1
          ? 'الظواهر الكهربائية: ثنائي القطب RC'
          : 'التطورات الرتيبة: المتابعة الزمنية لتحول كيميائي',
      'fr': unit == 1 ? 'Phénomènes électriques : le dipôle RC' : "Évolutions monotones : suivi temporel d'une transformation chimique",
    },
  },
  'estimated_minutes': 12,
  'i18n': {
    lang: {
      'title':
          title ??
          (lang == 'ar'
              ? r'شحن مكثفة وتفريغها: المعادلة التفاضلية \(\frac{du_C}{dt} + \frac{u_C}{RC} = \frac{E}{RC}\)'
              : r"Charge et décharge d'un condensateur : l'équation différentielle \(\frac{du_C}{dt} + \frac{u_C}{RC} = \frac{E}{RC}\)"),
      'blocks': _blocks(lang),
    },
  },
};

Map<String, dynamic> _short(
  int id,
  int position,
  int unit,
  String ar,
  String fr,
) => {
  'id': id,
  'position': position,
  'source_lang': 'ar',
  'unit': _lesson(0, 0, 'ar', unit: unit)['unit'],
  'estimated_minutes': 9,
  'i18n': {
    'ar': {
      'title': ar,
      'blocks': [
        {'id': 'b1', 'type': 'paragraph', 'content': ar},
      ],
    },
    'fr': {
      'title': fr,
      'blocks': [
        {'id': 'b1', 'type': 'paragraph', 'content': fr},
      ],
    },
  },
};

/// The physics module: 2 chapters, the two rich lessons + shorter ones.
Map<String, dynamic> physicsBundle() => {
  'schema_version': 2,
  'module': {'id': physicsModule, 'name': 'العلوم الفيزيائية'},
  'version': 1,
  'languages': ['ar', 'fr'],
  'lessons': [
    _lesson(lessonAr, 1, 'ar'),
    _lesson(
      lessonFr,
      2,
      'fr',
      title: "Charge d'un condensateur (version française du cours)",
    ),
    _short(
      503,
      3,
      1,
      'تفريغ مكثفة في ناقل أومي',
      "Décharge d'un condensateur dans un conducteur ohmique",
    ),
    _short(
      504,
      4,
      1,
      r'الطاقة المخزنة في مكثفة \(\mathcal{E} = \frac{1}{2}CU^{2}\)',
      r"Énergie stockée dans un condensateur \(\mathcal{E} = \frac{1}{2}CU^{2}\)",
    ),
    _short(
      505,
      5,
      2,
      'التحولات السريعة والتحولات البطيئة',
      'Transformations rapides et transformations lentes',
    ),
    _short(
      506,
      6,
      2,
      'المتابعة الزمنية لتحول كيميائي عن طريق قياس الناقلية',
      "Suivi temporel d'une transformation par conductimétrie",
    ),
    _short(
      507,
      7,
      2,
      r'السرعة الحجمية للتفاعل \(v = \frac{1}{V}\frac{dx}{dt}\) وزمن نصف التفاعل \(t_{1/2}\)',
      r'Vitesse volumique de réaction \(v = \frac{1}{V}\frac{dx}{dt}\) et temps de demi-réaction \(t_{1/2}\)',
    ),
  ],
  'resources': const <Object?>[],
  'glossary': const <Object?>[],
};

/// The bac subjects of a sciences expérimentales student (names as the server sends them).
const _modules = [
  (3001, 'الرياضيات', 24, 9),
  (physicsModule, 'العلوم الفيزيائية', 7, 2),
  (3003, 'علوم الطبيعة والحياة', 18, 18),
  (3005, 'اللغة العربية وآدابها', 12, 0),
  (3006, 'Langue française', 10, 3),
  (3007, 'English language', 10, 1),
  (3008, 'الفلسفة', 14, 0),
  (3009, 'التاريخ والجغرافيا', 16, 4),
  (3010, 'العلوم الإسلامية', 8, 8),
];

Future<void> seedModules(AppDatabase db) async {
  for (final (id, name, count, done) in _modules) {
    await db
        .into(db.modules)
        .insertOnConflictUpdate(
          ModulesCompanion.insert(
            id: Value(id),
            name: name,
            serverVersion: const Value(1),
            localVersion: Value(id == physicsModule ? 1 : 0),
            lessonCount: Value(count),
            lessonsDone: Value(done),
          ),
        );
  }
}

Future<void> seedPhysics(AppDatabase db) async {
  await BundleImporter(db).importBundle(physicsBundle());
  final progress = ProgressRepository(db, OutboxRepository(db));
  await progress.completeLesson(503);
  await progress.saveReadingPosition(504, 'b1', 0.4);
}

Map<String, dynamic> _t(String ar, String fr, [String? en]) => {
  'ar': ar,
  'fr': fr,
  'en': en ?? fr,
};

/// A bac-like mock exam: Arabic + French, long formulas, a table, a figure.
Map<String, dynamic> mockPaper() => {
  'id': examPaperId,
  'module_id': physicsModule,
  'ref': 'mock_01',
  'position': 1,
  'schema': 'kl-exams-1.0',
  'duration_min': 210,
  'total_points': 20,
  'title': _t(
    'امتحان تجريبي في العلوم الفيزيائية - الموضوع الأول',
    'Examen blanc de sciences physiques - Sujet 1',
    'Physics mock exam - Subject 1',
  ),
  'exercises': [
    {
      'id': 'ex1',
      'points': 6,
      'title': _t(
        'التمرين الأول: ثنائي القطب RC (06 نقاط)',
        'Exercice 1 : le dipôle RC (06 points)',
        'Exercise 1: the RC circuit (6 points)',
      ),
      'statement': _t(
        r'نحقق دارة كهربائية تتكون من مولد توتره \(E = 12\,\mathrm{V}\) وناقل أومي مقاومته \(R = 2{,}2\,\mathrm{k\Omega}\) ومكثفة سعتها \(C\) غير مشحونة. نتابع تطور التوتر \(u_C(t)\) فنحصل على المعادلة \(u_C(t) = E\left(1 - e^{-\frac{t}{\tau}}\right) \quad\text{avec}\quad \tau = RC = 2{,}2\times10^{3}\times4{,}7\times10^{-6}\,\mathrm{s}\).',
        r"On réalise un circuit comportant un générateur de tension \(E = 12\,\mathrm{V}\), un conducteur ohmique \(R = 2{,}2\,\mathrm{k\Omega}\) et un condensateur de capacité \(C\) déchargé. On obtient \(u_C(t) = E\left(1 - e^{-\frac{t}{\tau}}\right) \quad\text{avec}\quad \tau = RC = 2{,}2\times10^{3}\times4{,}7\times10^{-6}\,\mathrm{s}\).",
      ),
      'table': _table('ar'),
      'parts': [
        {
          'id': '1',
          'points': 1.5,
          'prompt': _t(
            r'بتطبيق قانون جمع التوترات، بيّن أن المعادلة التفاضلية التي يحققها التوتر \(u_C\) تكتب على الشكل: \[\frac{du_C}{dt} + \frac{1}{RC}\,u_C = \frac{E}{RC}\]',
            r"En appliquant la loi d'additivité des tensions, montrer que \(u_C\) vérifie : \[\frac{du_C}{dt} + \frac{1}{RC}\,u_C = \frac{E}{RC}\]",
          ),
          'solution_steps': [
            _t(
              r'\(u_R + u_C = E\) و \(u_R = R\,i = RC\,\frac{du_C}{dt}\)',
              r'\(u_R + u_C = E\) et \(u_R = R\,i = RC\,\frac{du_C}{dt}\)',
            ),
            _t(
              r'نقسم على \(RC\): \(\frac{du_C}{dt} + \frac{1}{RC}u_C = \frac{E}{RC}\)',
              r'On divise par \(RC\) : \(\frac{du_C}{dt} + \frac{1}{RC}u_C = \frac{E}{RC}\)',
            ),
          ],
          'final_answer': _t(
            r'\(\frac{du_C}{dt} + \frac{1}{RC}u_C = \frac{E}{RC}\)',
            r'\(\frac{du_C}{dt} + \frac{1}{RC}u_C = \frac{E}{RC}\)',
          ),
          'marking': [
            {
              'points': 0.5,
              'criterion': _t(
                'قانون جمع التوترات',
                "Loi d'additivité des tensions",
              ),
            },
            {
              'points': 1,
              'criterion': _t(
                'الوصول إلى المعادلة التفاضلية مع التبرير الكامل لكل خطوة',
                "Obtention de l'équation différentielle avec justification complète de chaque étape",
              ),
            },
          ],
        },
        {
          'id': '2',
          'points': 4.5,
          'prompt': _t(
            r'تحقق أن \(u_C(t) = A\left(1 - e^{-\alpha t}\right)\) حل لها، ثم عبّر عن \(A\) و \(\alpha\) بدلالة \(E\) و \(R\) و \(C\). احسب قيمة السعة \(C\) إذا علمت أن \(\tau = 1{,}03\times10^{-2}\,\mathrm{s}\).',
            r"Vérifier que \(u_C(t) = A\left(1 - e^{-\alpha t}\right)\) est solution, puis exprimer \(A\) et \(\alpha\) en fonction de \(E\), \(R\) et \(C\). Calculer \(C\) sachant que \(\tau = 1{,}03\times10^{-2}\,\mathrm{s}\).",
          ),
          'solution_steps': [
            _t(
              r'\(\frac{du_C}{dt} = A\alpha\,e^{-\alpha t}\) ومنه \(A\alpha e^{-\alpha t} + \frac{A}{RC} - \frac{A}{RC}e^{-\alpha t} = \frac{E}{RC}\)',
              r"\(\frac{du_C}{dt} = A\alpha\,e^{-\alpha t}\) d'où \(A\alpha e^{-\alpha t} + \frac{A}{RC} - \frac{A}{RC}e^{-\alpha t} = \frac{E}{RC}\)",
            ),
            _t(
              r'بالمطابقة: \(A = E = 12\,\mathrm{V}\) و \(\alpha = \frac{1}{RC}\)',
              r'Par identification : \(A = E = 12\,\mathrm{V}\) et \(\alpha = \frac{1}{RC}\)',
            ),
            _t(
              r'\(C = \frac{\tau}{R} = \frac{1{,}03\times10^{-2}}{2{,}2\times10^{3}} \approx 4{,}7\times10^{-6}\,\mathrm{F} = 4{,}7\,\mu\mathrm{F}\)',
              r'\(C = \frac{\tau}{R} = \frac{1{,}03\times10^{-2}}{2{,}2\times10^{3}} \approx 4{,}7\times10^{-6}\,\mathrm{F} = 4{,}7\,\mu\mathrm{F}\)',
            ),
          ],
          'final_answer': _t(
            r'\(C \approx 4{,}7\,\mu\mathrm{F}\)',
            r'\(C \approx 4{,}7\,\mu\mathrm{F}\)',
          ),
          'marking': const [],
        },
      ],
    },
    {
      'id': 'ex2',
      'points': 14,
      'title': _t(
        'التمرين الثاني: المتابعة الزمنية لتحول كيميائي (14 نقطة)',
        'Exercice 2 : suivi temporel (14 points)',
        'Exercise 2: kinetics (14 points)',
      ),
      'statement': _t(
        r'نمزج في اللحظة \(t = 0\) حجماً \(V_1 = 100\,\mathrm{mL}\) من محلول يود البوتاسيوم مع حجم \(V_2 = 100\,\mathrm{mL}\) من الماء الأكسجيني. معادلة التفاعل: \(\mathrm{H_2O_2(aq)} + 2\,\mathrm{I^-(aq)} + 2\,\mathrm{H_3O^+(aq)} \longrightarrow \mathrm{I_2(aq)} + 4\,\mathrm{H_2O(l)}\)',
        r"À \(t = 0\) on mélange \(V_1 = 100\,\mathrm{mL}\) d'iodure de potassium et \(V_2 = 100\,\mathrm{mL}\) d'eau oxygénée. Équation : \(\mathrm{H_2O_2(aq)} + 2\,\mathrm{I^-(aq)} + 2\,\mathrm{H_3O^+(aq)} \longrightarrow \mathrm{I_2(aq)} + 4\,\mathrm{H_2O(l)}\)",
      ),
      'figure': {
        'type': 'figure',
        'caption': _t(
          r'تطور التقدم \(x(t)\)',
          r"Évolution de l'avancement \(x(t)\)",
        ),
        'asset': {'type': 'svg', 'svg': _svg},
      },
      'parts': [
        {
          'id': '1',
          'points': 14,
          'prompt': _t(
            r'عرّف السرعة الحجمية للتفاعل ثم احسب قيمتها في اللحظة \(t = 0\) علماً أن \(v_{vol}(0) = \frac{1}{V_T}\left(\frac{dx}{dt}\right)_{t=0} = \frac{1}{0{,}2}\times\frac{2{,}4\times10^{-3}}{6}\,\mathrm{mol\cdot L^{-1}\cdot min^{-1}}\)',
            r"Définir la vitesse volumique puis la calculer à \(t = 0\), sachant que \(v_{vol}(0) = \frac{1}{V_T}\left(\frac{dx}{dt}\right)_{t=0} = \frac{1}{0{,}2}\times\frac{2{,}4\times10^{-3}}{6}\,\mathrm{mol\cdot L^{-1}\cdot min^{-1}}\)",
          ),
          'solution_steps': [
            _t(
              r'\(v_{vol} = \frac{1}{V_T}\frac{dx}{dt}\)',
              r'\(v_{vol} = \frac{1}{V_T}\frac{dx}{dt}\)',
            ),
          ],
          'final_answer': _t(
            r'\(v_{vol}(0) = 2\times10^{-3}\,\mathrm{mol\cdot L^{-1}\cdot min^{-1}}\)',
            r'\(v_{vol}(0) = 2\times10^{-3}\,\mathrm{mol\cdot L^{-1}\cdot min^{-1}}\)',
          ),
          'marking': [
            {'points': 7, 'criterion': _t('التعريف', 'La définition')},
            {'points': null, 'criterion': _t('الوحدة', "L'unité")},
          ],
        },
      ],
    },
  ],
};

Future<void> seedExam(
  AppDatabase db, {
  required AttemptStatus status,
  String attemptId = 'a1',
}) async {
  final store = AssessStore(db, OutboxRepository(db));
  await store.applyManifest(
    physicsModule,
    {
      'practice': const [],
      'exams': [
        {
          'id': examPaperId,
          'rev': 'e1',
          'title': mockPaper()['title'],
          'duration_min': 210,
        },
      ],
    },
    fetchPractice: (_) async => const [],
    fetchPaper: (_) async => mockPaper(),
  );
  final now = DateTime.now();
  await store.saveAttempt(
    ExamAttempt(
      attemptId: attemptId,
      paperId: examPaperId,
      status: status,
      startedAt: now.subtract(const Duration(minutes: 20)),
      finishedAt: status == AttemptStatus.finished ? now : null,
      at: now,
      scores: status == AttemptStatus.finished
          ? const {'ex1/1': 1.25, 'ex2/1': 9.5}
          : const {},
    ),
  );
}
