// Gallery-only sample data for the Study tab and the Home spotlight.
// Arabic = Fusha with the unit names of the Algerian 3AS programme (SE);
// each text sits next to its French / English meaning. NEEDS NATIVE CHECK.

import '../study/study_models.dart';
import '../tokens.dart';

String _t(String lang, String ar, String fr, String en) => switch (lang) {
  'ar' => ar,
  'fr' => fr,
  _ => en,
};

List<StudySubject> mockSubjects(String lang) => [
  StudySubject(
    subject: FSubject.physics,
    name: _t(lang, 'الفيزياء', 'Physique', 'Physics'),
    units: [
      StudyUnit(
        index: 1,
        title: _t(
          lang,
          'التحولات النووية',
          'Transformations nucléaires',
          'Nuclear transformations',
        ),
        lessonsTotal: 6,
        lessonsDone: 6,
        quizScore: 0.86,
        sizeKb: 420,
        download: UnitDownload.done,
      ),
      StudyUnit(
        index: 2,
        title: _t(
          lang,
          'الظواهر الكهربائية',
          'Phénomènes électriques',
          'Electrical phenomena',
        ),
        lessonsTotal: 7,
        lessonsDone: 3,
        quizScore: 0.55,
        sizeKb: 1240,
        download: UnitDownload.downloading,
        downloadPct: 40,
      ),
      StudyUnit(
        index: 3,
        title: _t(
          lang,
          'تطور جملة ميكانيكية',
          "Évolution d'un système mécanique",
          'How a mechanical system evolves',
        ),
        lessonsTotal: 8,
        sizeKb: 1630,
      ),
      StudyUnit(
        index: 4,
        title: _t(
          lang,
          'الظواهر الاهتزازية',
          'Phénomènes oscillatoires',
          'Oscillations',
        ),
        lessonsTotal: 5,
        sizeKb: 980,
        download: UnitDownload.failed,
      ),
    ],
  ),
  StudySubject(
    subject: FSubject.chemistry,
    name: _t(lang, 'الكيمياء', 'Chimie', 'Chemistry'),
    units: [
      StudyUnit(
        index: 1,
        title: _t(
          lang,
          'المتابعة الزمنية لتحول كيميائي',
          "Suivi temporel d'une transformation",
          'Following a reaction over time',
        ),
        lessonsTotal: 6,
        lessonsDone: 2,
        quizScore: 0.4,
        sizeKb: 640,
        download: UnitDownload.done,
      ),
      StudyUnit(
        index: 2,
        title: _t(
          lang,
          'تطور جملة كيميائية نحو حالة التوازن',
          "Évolution vers l'équilibre",
          'Towards equilibrium',
        ),
        lessonsTotal: 6,
        sizeKb: 720,
      ),
    ],
  ),
  StudySubject(
    subject: FSubject.maths,
    name: _t(lang, 'الرياضيات', 'Mathématiques', 'Maths'),
    units: [
      StudyUnit(
        index: 1,
        title: _t(lang, 'الدوال العددية', 'Fonctions numériques', 'Functions'),
        lessonsTotal: 9,
        lessonsDone: 9,
        quizScore: 0.92,
        sizeKb: 510,
        download: UnitDownload.done,
      ),
      StudyUnit(
        index: 2,
        title: _t(
          lang,
          'الدالة الأسية',
          'Fonction exponentielle',
          'The exponential function',
        ),
        lessonsTotal: 7,
        lessonsDone: 4,
        quizScore: 0.62,
        sizeKb: 380,
        download: UnitDownload.done,
      ),
      StudyUnit(
        index: 3,
        title: _t(lang, 'المتتاليات العددية', 'Suites numériques', 'Sequences'),
        lessonsTotal: 8,
        sizeKb: 450,
      ),
    ],
  ),
  StudySubject(
    subject: FSubject.svt,
    name: _t(
      lang,
      'علوم الطبيعة والحياة',
      'Sciences de la nature et de la vie',
      'Natural & life sciences',
    ),
    units: [
      StudyUnit(
        index: 1,
        title: _t(
          lang,
          'تركيب البروتين',
          'Synthèse des protéines',
          'Protein synthesis',
        ),
        lessonsTotal: 8,
        lessonsDone: 1,
        quizScore: 0.2,
        sizeKb: 2900,
      ),
      StudyUnit(
        index: 2,
        title: _t(lang, 'الإنزيمات', 'Les enzymes', 'Enzymes'),
        lessonsTotal: 6,
        sizeKb: 2100,
      ),
    ],
  ),
];

List<StudyLesson> mockLessons(String lang) => [
  StudyLesson(
    index: 1,
    title: _t(
      lang,
      'المكثفة: تعريف وسعة',
      'Le condensateur : capacité',
      'The capacitor: capacitance',
    ),
    minutes: 8,
    done: true,
  ),
  StudyLesson(
    index: 2,
    title: _t(
      lang,
      'شحن المكثفة عبر ناقل أومي',
      'Charge à travers un conducteur ohmique',
      'Charging through a resistor',
    ),
    minutes: 12,
    done: true,
  ),
  StudyLesson(
    index: 3,
    title: _t(
      lang,
      'ثابت الزمن τ',
      'La constante de temps τ',
      'The time constant τ',
    ),
    minutes: 10,
    done: true,
  ),
  StudyLesson(
    index: 4,
    title: _t(
      lang,
      'تفريغ المكثفة',
      'Décharge du condensateur',
      'Discharging the capacitor',
    ),
    minutes: 11,
    started: true,
  ),
  StudyLesson(
    index: 5,
    title: _t(
      lang,
      'الطاقة المخزنة في المكثفة',
      "Énergie stockée",
      'Energy stored',
    ),
    minutes: 7,
  ),
  StudyLesson(
    index: 6,
    title: _t(lang, 'ثنائي القطب RL', 'Le dipôle RL', 'The RL circuit'),
    minutes: 13,
  ),
  StudyLesson(
    index: 7,
    title: _t(lang, 'تمارين البكالوريا', 'Exercices du bac', 'Bac exercises'),
    minutes: 20,
  ),
];

List<CheckQuestion> mockChecks(String lang) => [
  CheckQuestion(
    question: _t(
      lang,
      'ما هو الأكسجين في القشرة الأرضية؟',
      "Dans l'écorce terrestre, l'oxygène est :",
      "In the Earth's crust, oxygen is:",
    ),
    options: [
      _t(
        lang,
        'العنصر الأكثر وفرة',
        "l'élément le plus abondant",
        'the most abundant element',
      ),
      _t(lang, 'عنصرًا نادرًا', 'un élément rare', 'a rare element'),
    ],
    correct: 0,
  ),
  CheckQuestion(
    question: _t(
      lang,
      'درجة أكسدة الأكسجين المعتادة هي:',
      "Le degré d'oxydation habituel de l'oxygène est :",
      "Oxygen's usual oxidation state is:",
    ),
    options: ['+II', '−II', '0'],
    correct: 1,
  ),
];

/// home.json "spotlight" with every slide type (times relative to [now]).
List<Map<String, dynamic>> mockSpotlight(DateTime now) {
  String iso(DateTime t) => t.toIso8601String();
  return [
    {
      'id': 'sp-live',
      'type': 'live',
      'subject': 'physics',
      'starts_at': iso(now.add(const Duration(minutes: 12))),
      'ends_at': iso(now.add(const Duration(minutes: 40))),
      'priority': 5,
      'params': {
        'title': {
          'ar': 'مباراة: ثنائي القطب RC',
          'fr': 'Match : dipôle RC',
          'en': 'Match: the RC circuit',
        },
        'count': 41,
      },
      'action': 'fhemt://live/g1',
    },
    {
      'id': 'sp-challenge',
      'type': 'challenge',
      'priority': 8,
      'params': {
        'title': {
          'ar': 'تحدي الشتاء',
          'fr': "Défi d'hiver",
          'en': 'Winter challenge',
        },
        'line': {
          'ar': '14 يومًا · من 17 ديسمبر',
          'fr': '14 jours · dès le 17 décembre',
          'en': '14 days · from 17 December',
        },
      },
      'action': 'fhemt://challenge/winter',
    },
    {
      'id': 'sp-personal-friend',
      'type': 'personal',
      'priority': 7,
      'params': {
        'kind': 'friend_challenge',
        'title': {
          'ar': '@student_27 تحدّاك في الفيزياء',
          'fr': '@student_27 te défie en physique',
          'en': '@student_27 challenged you in physics',
        },
        'line': {
          'ar': 'ينتهي بعد 40 ساعة',
          'fr': 'Expire dans 40 h',
          'en': 'Ends in 40 h',
        },
      },
      'action': 'fhemt://duel/abc',
    },
    {
      'id': 'sp-personal-streak',
      'type': 'personal',
      'priority': 6,
      'params': {'kind': 'streak', 'days': 7},
    },
    {
      'id': 'sp-room',
      'type': 'room',
      'subject': 'svt',
      'priority': 4,
      'params': {
        'title': {
          'ar': 'علوم الطبيعة والحياة',
          'fr': 'SVT',
          'en': 'Natural & life sciences',
        },
        'count': 38,
      },
      'action': 'fhemt://room/r1',
    },
    {
      'id': 'sp-bac',
      'type': 'bac_countdown',
      'priority': 3,
      'params': {
        'days': 182,
        'line': {
          'ar': 'بكالوريا تجريبية هذا الأسبوع',
          'fr': 'Bac blanc cette semaine',
          'en': 'Mock bac this week',
        },
      },
    },
    {
      'id': 'sp-new',
      'type': 'new_content',
      'subject': 'maths',
      'priority': 2,
      'params': {
        'title': {
          'ar': 'وحدة جديدة: الأعداد المركبة',
          'fr': 'Nouveau : nombres complexes',
          'en': 'New: complex numbers',
        },
      },
    },
    {
      'id': 'sp-calendar',
      'type': 'calendar',
      'priority': 2,
      'params': {
        'title': {
          'ar': 'اختبارات الفصل الأول بعد 9 أيام',
          'fr': 'Examens du 1er trimestre dans 9 jours',
          'en': 'Term-1 exams in 9 days',
        },
      },
    },
    {
      'id': 'sp-video',
      'type': 'video_series',
      'subject': 'chemistry',
      'priority': 1,
      'params': {
        'title': {
          'ar': 'المتابعة الزمنية في 5 فيديوهات',
          'fr': 'Le suivi temporel en 5 vidéos',
          'en': 'Reaction kinetics in 5 videos',
        },
      },
    },
    {'id': 'sp-welcome', 'type': 'welcome_back', 'priority': 1, 'params': {}},
    {'id': 'sp-first', 'type': 'first_match', 'priority': 9, 'params': {}},
    {'id': 'sp-join', 'type': 'join_channels', 'priority': 8, 'params': {}},
    // Unknown type: skipped.
    {'id': 'sp-x', 'type': 'hologram', 'params': {}},
  ];
}
