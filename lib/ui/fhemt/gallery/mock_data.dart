// Mock data for the design gallery ONLY (never shipped to students).
// All counts are sample numbers for the look; real screens draw only what
// the server sends. Each Arabic text sits next to its French and English
// meaning ('fr' / 'en'). Arabic = simple Fusha with Algerian school terms,
// NEEDS NATIVE CHECK. Group names «سهارة 2027» ("night owls 2027", Darija)
// and «جماعة الفجر» ("dawn group") come from the founder's plan.

import '../models.dart';
import 'study_mock.dart';

String _iso(DateTime t) => t.toIso8601String();

/// A home.json as the Worker will send it (DESIGN_SPEC 6.1), times relative
/// to [now].
Map<String, dynamic> mockHomeJson(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return {
    'v': 1,
    'generated_at': _iso(now),
    'ttl_s': 900,
    'theme': 'default',
    'spotlight': mockSpotlight(now),
    'shelves': [
      {
        'id': 'banner',
        'type': 'banner',
        'data': {
          'kind': 'countdown',
          'days_left': 182,
          'milestone': {
            'ar': 'اختبارات الفصل الأول بعد 9 أيام',
            'fr': 'Examens du 1er trimestre dans 9 jours',
            'en': 'Term 1 exams in 9 days',
          },
        },
      },
      {
        'id': 'live',
        'type': 'live',
        'items': [
          {
            'game_id': 'g1',
            'subject': 'physics',
            'starts_at': _iso(now.add(const Duration(minutes: 12))),
            'title': {
              'ar': 'مباراة العلوم الفيزيائية: ثنائي القطب RC',
              'fr': 'Match de physique : dipôle RC',
              'en': 'Physics match: the RC circuit',
            },
            'players_registered': 41,
          },
          {
            'game_id': 'g2',
            'subject': 'maths',
            'night': true,
            'starts_at': _iso(today.add(const Duration(hours: 21))),
            'title': {
              'ar': 'سهرة المنافسة: الدوال الأسية',
              'fr': 'Night Battle : fonctions exponentielles',
              'en': 'Night Battle: exponential functions',
            },
          },
          {
            'game_id': 'g0',
            'subject': 'chemistry',
            'replay': true,
            'starts_at': _iso(today.add(const Duration(hours: 18))),
            'title': {
              'ar': 'إعادة: المتابعة الزمنية لتحول كيميائي',
              'fr': 'Rediffusion : suivi temporel',
              'en': 'Replay: following a reaction over time',
            },
          },
        ],
      },
      {
        'id': 'mine',
        'type': 'mine',
        'items': [
          {
            'kind': 'continue',
            'module_id': 3002,
            'chapter': 2,
            'progress': 0.4,
            'title': {
              'ar': 'الظواهر الكهربائية: شحن المكثفة',
              'fr': "Phénomènes électriques : charge d'un condensateur",
              'en': 'Electrical phenomena: charging a capacitor',
            },
          },
          {
            'kind': 'group',
            'title': {
              'ar': 'سهارة 2027',
              'fr': 'Sahara 2027',
              'en': 'Sahara 2027',
            },
            'done': 14,
            'goal': 20,
          },
          {
            'kind': 'challenge',
            'title': {
              'ar': 'تحدي 3 أيام',
              'fr': 'Défi 3 jours',
              'en': '3-day challenge',
            },
            'day': 2,
            'of': 3,
          },
        ],
      },
      {
        'id': 'channels',
        'type': 'channels',
        'mine': [
          {
            'id': 'phy-se',
            'subject': 'physics',
            'name': {
              'ar': 'العلوم الفيزيائية · علوم تجريبية',
              'fr': 'Sciences physiques · SE',
              'en': 'Physical sciences · SE',
            },
            'unread': 2,
            'live_now': true,
          },
          {
            'id': 'official',
            'subject': 'general',
            'name': {
              'ar': 'فهمت · رسمي',
              'fr': 'Fhemt Officiel',
              'en': 'Fhemt Official',
            },
            'unread': 1,
          },
          {
            'id': 'countdown',
            'subject': 'general',
            'name': {
              'ar': 'العد التنازلي · بكالوريا 2027',
              'fr': 'Compte à rebours',
              'en': 'Bac countdown',
            },
          },
        ],
        'suggested': [
          {
            'id': 'svt-se',
            'subject': 'svt',
            'name': {
              'ar': 'علوم الطبيعة والحياة · علوم تجريبية',
              'fr': 'SVT · SE',
              'en': 'Natural & life sciences · SE',
            },
            'latest': {
              'ar': 'سؤال اليوم: أين يتم تركيب البروتين في الخلية؟',
              'fr': 'Question du jour : où se fait la synthèse des protéines ?',
              'en': 'Question of the day: where are proteins made in the cell?',
            },
          },
          {
            'id': 'math-se',
            'subject': 'maths',
            'name': {
              'ar': 'الرياضيات · علوم تجريبية',
              'fr': 'Maths · SE',
              'en': 'Maths · SE',
            },
            'latest': {
              'ar': 'خطأ اليوم: نهاية \u2066e^x\u2069 عند \u2066−∞\u2069',
              'fr': "Erreur du jour : limite de e^x en −∞",
              'en': 'Mistake of the day: the limit of e^x at −∞',
            },
          },
        ],
      },
      {
        'id': 'schedule',
        'type': 'schedule',
        'items': [
          {
            'room_id': 'r1',
            'subject': 'svt',
            'starts_at': _iso(
              today.add(const Duration(hours: 17, minutes: 30)),
            ),
            'ends_at': _iso(today.add(const Duration(hours: 23))),
            'title': {
              'ar': 'غرفة المراجعة: علوم الطبيعة والحياة',
              'fr': 'Salle de révision : SVT',
              'en': 'Revision room: SVT',
            },
            'studying_now': 38,
          },
          {
            'room_id': 'r2',
            'subject': 'maths',
            'starts_at': _iso(today.add(const Duration(hours: 21))),
            'title': {
              'ar': 'غرفة المراجعة: الرياضيات',
              'fr': 'Salle de révision : maths',
              'en': 'Revision room: maths',
            },
          },
        ],
      },
      {
        'id': 'groups',
        'type': 'groups',
        'items': [
          {
            'name': {
              'ar': 'سهارة 2027',
              'fr': 'Sahara 2027',
              'en': 'Sahara 2027',
            },
            'when': {
              'ar': 'بعد العشاء',
              'fr': 'Après le dîner',
              'en': 'After dinner',
            },
            'size': 8,
            'seats_free': 3,
          },
          {
            'name': {
              'ar': 'جماعة الفجر',
              'fr': "Groupe de l'aube",
              'en': 'Dawn group',
            },
            'when': {
              'ar': 'في الصباح الباكر',
              'fr': 'Tôt le matin',
              'en': 'Early morning',
            },
            'size': 6,
            'seats_free': 5,
          },
        ],
      },
      {
        'id': 'challenges',
        'type': 'challenges',
        'items': [
          {
            'title': {
              'ar': 'تحدي الشتاء',
              'fr': "Défi d'hiver",
              'en': 'Winter challenge',
            },
            'days': 14,
          },
          {
            'title': {'ar': '66 يومًا', 'fr': '66 jours', 'en': '66 days'},
            'days': 66,
          },
          {
            'title': {
              'ar': '10 دقائق كل يوم',
              'fr': '10 min par jour',
              'en': '10 minutes a day',
            },
            'days': 7,
          },
        ],
      },
      {
        'id': 'question',
        'type': 'question',
        'item': {
          'subject': 'chemistry',
          'year': 2023,
          'question': {
            'ar': 'زمن نصف التفاعل \u2066t½\u2069 هو الزمن اللازم لـ:',
            'fr': 'Le temps de demi-réaction t½ est le temps pour que :',
            'en': 'The half-reaction time t½ is the time needed for:',
          },
          'options': [
            {
              'ar': 'استهلاك نصف المتفاعل المحد',
              'fr': 'consommer la moitié du réactif limitant',
              'en': 'half the limiting reactant to be used',
            },
            {
              'ar': 'بلوغ التقدم نصف قيمته النهائية',
              'fr': "l'avancement atteint la moitié de sa valeur finale",
              'en': 'the advancement to reach half its final value',
            },
            {
              'ar': 'انتهاء نصف التجربة',
              'fr': "la moitié de l'expérience",
              'en': 'half of the experiment',
            },
          ],
          'correct': 1,
          'counts': [41, 63, 9],
        },
      },
      {
        'id': 'open_quiz',
        'type': 'open_quiz',
        'items': [
          {
            'subject': 'maths',
            'opponent': 'bot',
            'title': {
              'ar': 'مبارزة: الأعداد المركبة',
              'fr': 'Duel : nombres complexes',
              'en': 'Duel: complex numbers',
            },
          },
        ],
      },
      {
        'id': 'mocks',
        'type': 'mocks',
        'data': {
          'title': {
            'ar': 'بكالوريا تجريبية في نهاية هذا الأسبوع',
            'fr': 'Bac blanc ce week-end',
            'en': 'Mock bac this weekend',
          },
        },
      },
      {
        'id': 'dream',
        'type': 'dream',
        'items': [
          {
            'name': {'ar': 'الطب', 'fr': 'Médecine', 'en': 'Medicine'},
          },
          {
            'name': {'ar': 'الصيدلة', 'fr': 'Pharmacie', 'en': 'Pharmacy'},
          },
          {
            'name': {'ar': 'الهندسة', 'fr': 'Ingénierie', 'en': 'Engineering'},
          },
          {
            'name': {
              'ar': 'الإعلام الآلي',
              'fr': 'Informatique',
              'en': 'Computer science',
            },
          },
        ],
      },
      // Unknown shelf: must be skipped without a crash.
      {'id': 'future', 'type': 'shelf_from_the_future', 'items': []},
    ],
  };
}

List<FhemtChannel> mockChannels(DateTime now, String lang) => [
  for (final j in <Map<String, dynamic>>[
    {
      'id': 'phy-se',
      'subject': 'physics',
      'joined': true,
      'unread': 2,
      'live_now': true,
      'name': {
        'ar': 'العلوم الفيزيائية · علوم تجريبية',
        'fr': 'Sciences physiques · 3AS Sciences',
        'en': 'Physical sciences · 3AS Sciences',
      },
      'latest': {
        'ar': 'الحصة بدأت: شحن المكثفة',
        'fr': 'La séance a commencé : charge du condensateur',
        'en': 'Session is on: charging a capacitor',
      },
      'latest_at': _iso(now.subtract(const Duration(minutes: 8))),
      'posts': {
        'ar': 'سؤال كل يوم وحصة على الساعة 20:00',
        'fr': 'Une question par jour, séance à 20:00',
        'en': 'A question a day, session at 20:00',
      },
    },
    {
      'id': 'official',
      'subject': 'general',
      'joined': true,
      'unread': 1,
      'name': {
        'ar': 'فهمت · رسمي',
        'fr': 'Fhemt Officiel',
        'en': 'Fhemt Official',
      },
      'latest': {
        'ar': 'برنامج المباشر لهذا الأسبوع',
        'fr': 'Le programme live de la semaine',
        'en': "This week's Live schedule",
      },
      'latest_at': _iso(now.subtract(const Duration(days: 1))),
      'posts': {
        'ar': 'الأخبار والمباشر والتحديات',
        'fr': 'Nouvelles, live et défis',
        'en': 'News, Live and challenges',
      },
    },
    {
      'id': 'countdown',
      'subject': 'general',
      'joined': false,
      'name': {
        'ar': 'العد التنازلي · بكالوريا 2027',
        'fr': 'Compte à rebours · Bac 2027',
        'en': 'Bac 2027 countdown',
      },
      'latest': {
        'ar': 'بقي 182 يومًا. نصيحة اليوم: راجع بحل الأسئلة، لا بالقراءة فقط.',
        'fr': 'J-182. Astuce : révise avec des questions, pas seulement en lisant.',
        'en': '182 days left. Tip: revise with questions, not only by reading.',
      },
      'posts': {
        'ar': 'الأيام المتبقية، نصيحة، وسؤال بكالوريا',
        'fr': 'Jours restants, une astuce, une question du bac',
        'en': 'Days left, one tip, one past bac question',
      },
    },
    {
      'id': 'svt-se',
      'subject': 'svt',
      'joined': false,
      'name': {
        'ar': 'علوم الطبيعة والحياة · علوم تجريبية',
        'fr': 'SVT · 3AS Sciences',
        'en': 'Natural & life sciences · 3AS Sciences',
      },
      'latest': {
        'ar': 'سؤال اليوم: أين يتم تركيب البروتين في الخلية؟',
        'fr': 'Où se fait la synthèse des protéines ?',
        'en': 'Where are proteins made in the cell?',
      },
      'posts': {
        'ar': 'سؤال كل يوم وحصة على الساعة 20:00',
        'fr': 'Une question par jour, séance à 20:00',
        'en': 'A question a day, session at 20:00',
      },
    },
    {
      'id': 'math-se',
      'subject': 'maths',
      'joined': false,
      'name': {
        'ar': 'الرياضيات · علوم تجريبية',
        'fr': 'Maths · 3AS Sciences',
        'en': 'Maths · 3AS Sciences',
      },
      'latest': {
        'ar': 'خطأ اليوم: نهاية \u2066e^x\u2069 عند \u2066−∞\u2069',
        'fr': "Erreur du jour : limite de e^x en −∞",
        'en': 'Mistake of the day: the limit of e^x at −∞',
      },
      'posts': {
        'ar': 'سؤال كل يوم وحصة على الساعة 20:00',
        'fr': 'Une question par jour, séance à 20:00',
        'en': 'A question a day, session at 20:00',
      },
    },
  ])
    FhemtChannel.fromJson(j, lang),
];

/// A physics channel day: the 6 post types.
List<ChannelPost> mockPosts(DateTime now, {bool sessionLive = true}) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime at(int h, [int m = 0]) => today.add(Duration(hours: h, minutes: m));
  final raw = <Map<String, dynamic>>[
    {
      'id': 'p0',
      'type': 'simple',
      'at': _iso(at(-4)),
      'chapter': 2,
      'concept': {
        'ar': 'ثابت الزمن τ',
        'fr': 'La constante de temps τ',
        'en': 'The time constant τ',
      },
      'text': {
        'ar': '\u2066τ = R·C\u2069 يقيس سرعة شحن المكثفة.\nكلما كبر τ، كان الشحن أبطأ.\nبعد مدة τ واحدة، يبلغ التوتر \u206663%\u2069 من E.',
        'fr': "τ = R·C mesure la vitesse de charge.\nPlus τ est grand, plus la charge est lente.\nAprès un τ, la tension atteint 63 % de E.",
        'en': 'τ = R·C tells how fast the capacitor charges.\nThe bigger τ, the slower it charges.\nAfter one τ, the voltage reaches 63% of E.',
      },
      'example': {
        'ar': '\u2066R = 1 kΩ\u2069 و \u2066C = 100 µF ⇒ τ = 0.1 s\u2069',
        'fr': 'R = 1 kΩ et C = 100 µF ⇒ τ = 0,1 s',
        'en': 'R = 1 kΩ and C = 100 µF ⇒ τ = 0.1 s',
      },
      'simpler': {
        'ar': 'تخيّل τ كأنه "وقت تسخين" المكثفة: كلما كبر، طال الانتظار.',
        'fr': 'Imagine τ comme le « temps de chauffe » du condensateur : grand = longue attente.',
        'en':
            'Think of τ as the capacitor\'s "warm-up time": big = a long wait.',
      },
      'has_video': true,
      'reactions': {'👍': 18, '💡': 9},
      'replies': {'got_it': 12, 'again': 3},
    },
    {
      'id': 'p1',
      'type': 'lesson',
      'at': _iso(at(8)),
      'chapter': 2,
      'progress': 0.4,
      'title': {
        'ar': 'شحن المكثفة عبر ناقل أومي',
        'fr': "Charge d'un condensateur à travers un conducteur ohmique",
        'en': 'Charging a capacitor through a resistor',
      },
      'summary': {
        'ar': 'كيف يتغير التوتر \u2066uC(t)\u2069 مع الزمن، وأين نقرأ ثابت الزمن على المنحنى.',
        'fr': 'Comment uC(t) évolue et où lire τ sur la courbe.',
        'en': 'How uC(t) changes over time and where to read τ on the curve.',
      },
      'reactions': {'👍': 23, '🔥': 7},
      'my_reaction': '🔥',
      'replies': {'got_it': 8},
    },
    {
      'id': 'p2',
      'type': 'poll',
      'at': _iso(at(13)),
      'chapter': 2,
      'year': 2022,
      'question': {
        'ar': 'عند \u2066t = 5τ\u2069، المكثفة:',
        'fr': 'À t = 5τ, le condensateur est :',
        'en': 'At t = 5τ, the capacitor is:',
      },
      'options': [
        {
          'ar': 'مشحونة كليًا تقريبًا',
          'fr': 'presque entièrement chargé',
          'en': 'almost fully charged',
        },
        {'ar': 'مشحونة بالنصف', 'fr': 'à moitié chargé', 'en': 'half charged'},
        {'ar': 'فارغة', 'fr': 'vide', 'en': 'empty'},
      ],
      'correct': 0,
      'counts': [52, 17, 4],
      'reactions': {'🤯': 5},
    },
    {
      'id': 'p3',
      'type': 'mistake',
      'at': _iso(at(18)),
      'intro': {
        'ar': 'حسب تلميذ τ بهذه الطريقة:',
        'fr': 'Un élève a calculé τ ainsi :',
        'en': 'A student found τ like this:',
      },
      'lines': [
        'R = 2 kΩ , C = 50 µF',
        'τ = R + C',
        'τ = 2000 + 0.00005 ≈ 2000 s',
      ],
      'wrong_line': 1,
      'why': {
        'ar': '\u2066τ = R × C\u2069 وليس \u2066R + C\u2069. الصحيح: \u2066τ = 0.1 s\u2069.',
        'fr': 'τ = R × C, pas R + C. Juste : τ = 0,1 s.',
        'en': 'τ = R × C, not R + C. Right: τ = 0.1 s.',
      },
      'reactions': {'😮': 11, '💡': 6},
    },
    {
      'id': 'p4',
      'type': 'session',
      'at': _iso(at(19, 55)),
      'starts_at': _iso(
        sessionLive ? now.subtract(const Duration(minutes: 10)) : at(20),
      ),
      'ends_at': _iso(
        sessionLive ? now.add(const Duration(minutes: 50)) : at(21),
      ),
      'topic': {
        'ar': 'الليلة: تفريغ المكثفة + 3 أسئلة بكالوريا',
        'fr': 'Ce soir : décharge + 3 questions du bac',
        'en': 'Tonight: discharging + 3 bac questions',
      },
      'studying_now': 27,
    },
    {
      'id': 'p5',
      'type': 'reveal',
      'at': _iso(at(-3, 30)),
      'question': {
        'ar': 'عند \u2066t = 5τ\u2069، المكثفة:',
        'fr': 'À t = 5τ, le condensateur est :',
        'en': 'At t = 5τ, the capacitor is:',
      },
      'answer': {
        'ar': 'مشحونة كليًا تقريبًا (99%)',
        'fr': 'presque entièrement chargé (99 %)',
        'en': 'almost fully charged (99%)',
      },
      'explanation': {
        'ar': '\u2066uC(5τ) = E(1 − e⁻⁵) ≈ 0.99E\u2069. لهذا نعتبر أن النظام الدائم يتحقق بعد 5τ.',
        'fr': 'uC(5τ) = E(1 − e⁻⁵) ≈ 0,99E : régime permanent après 5τ.',
        'en': 'uC(5τ) = E(1 − e⁻⁵) ≈ 0.99E: steady state after 5τ.',
      },
      'reactions': {'👍': 14},
    },
  ];
  return [for (final j in raw) ?ChannelPost.fromJson(j)];
}
