// Gallery-only Reels sample items (ar = Fusha, NEEDS NATIVE CHECK; fr / en
// = meaning). Real items come from the student's stream, current chapters
// and weak spots; the order from a Worker later.

import '../reels/reels_models.dart';
import '../tokens.dart';

Map<String, String> _t(String ar, String fr, String en) => {
  'ar': ar,
  'fr': fr,
  'en': en,
};

/// The base feed: no videos at all.
List<ReelItem> mockReelBase() => [
  ReelItem(
    id: 'q1',
    kind: ReelKind.quiz,
    subject: FSubject.physics,
    chapter: 2,
    data: {
      'question': _t(
        'وحدة ثابت الزمن τ هي:',
        'L’unité de τ est :',
        'The unit of τ is:',
      ),
      'options': [
        _t('الثانية s', 'la seconde s', 'the second s'),
        _t('الفاراد F', 'le farad F', 'the farad F'),
        _t('الأوم Ω', 'l’ohm Ω', 'the ohm Ω'),
      ],
      'correct': 0,
      'solution': _t(
        'τ = R·C و Ω·F = s.',
        'τ = R·C et Ω·F = s.',
        'τ = R·C and Ω·F = s.',
      ),
    },
  ),
  ReelItem(
    id: 'f1',
    kind: ReelKind.flash,
    subject: FSubject.svt,
    chapter: 1,
    weakSpot: true,
    data: {
      'front': _t(
        'ما دور الحمض الريبي النووي الرسول ARNm؟',
        'Rôle de l’ARNm ?',
        'What does mRNA do?',
      ),
      'back': _t(
        'ينقل المعلومة الوراثية من النواة إلى الريبوزومات.',
        'Il porte l’information génétique du noyau aux ribosomes.',
        'It carries the genetic message from the nucleus to the ribosomes.',
      ),
    },
  ),
  ReelItem(
    id: 'c1',
    kind: ReelKind.carousel,
    subject: FSubject.maths,
    chapter: 2,
    data: {
      'title': _t(
        'الدالة الأسية في 3 نقاط',
        "L'exponentielle en 3 points",
        'The exponential in 3 points',
      ),
      'slides': [
        _t(
          'eˣ > 0 من أجل كل عدد حقيقي x.',
          'eˣ > 0 pour tout réel x.',
          'eˣ > 0 for every real x.',
        ),
        _t(
          'مشتقة eˣ هي eˣ.',
          'La dérivée de eˣ est eˣ.',
          'The derivative of eˣ is eˣ.',
        ),
        _t(
          'نهاية eˣ عند −∞ هي 0.',
          'eˣ tend vers 0 en −∞.',
          'eˣ tends to 0 at −∞.',
        ),
      ],
    },
  ),
  ReelItem(
    id: 'k1',
    kind: ReelKind.fact,
    subject: FSubject.chemistry,
    data: {
      'text': _t(
        'زمن نصف التفاعل لا يعني أن التفاعل انتهى بعد ضعفه.',
        'Le temps de demi-réaction ×2 ne veut pas dire que la réaction est finie.',
        'Twice the half-reaction time does not mean the reaction is over.',
      ),
    },
  ),
  ReelItem(
    id: 'q2',
    kind: ReelKind.quiz,
    subject: FSubject.chemistry,
    chapter: 1,
    data: {
      'question': _t(
        'السرعة الحجمية للتفاعل تتناقص مع الزمن لأن:',
        'La vitesse volumique diminue car :',
        'The reaction rate falls over time because:',
      ),
      'options': [
        _t(
          'تركيز المتفاعلات يتناقص',
          'la concentration des réactifs diminue',
          'the reactant concentration falls',
        ),
        _t('الحجم يزداد', 'le volume augmente', 'the volume grows'),
      ],
      'correct': 0,
      'solution': _t(
        'العامل الحركي هو التركيز.',
        'Le facteur cinétique est la concentration.',
        'Concentration is the kinetic factor.',
      ),
    },
  ),
  ReelItem(
    id: 'q3',
    kind: ReelKind.quiz,
    subject: FSubject.maths,
    chapter: 2,
    cached: false,
    data: {
      'question': _t(
        'حل المعادلة eˣ = 1 هو:',
        'La solution de eˣ = 1 est :',
        'The solution of eˣ = 1 is:',
      ),
      'options': const ['x = 0', 'x = 1', 'x = e'],
      'correct': 0,
    },
  ),
];

/// Videos (only some chapters have them).
List<ReelItem> mockReelVideos() => [
  ReelItem(
    id: 'v1',
    kind: ReelKind.video,
    subject: FSubject.physics,
    chapter: 2,
    data: {
      'title': _t(
        'لماذا تُشحن المكثفة ببطء؟',
        'Pourquoi le condensateur charge lentement ?',
        'Why does a capacitor charge slowly?',
      ),
      'seconds': 45,
      'size_mb': 1.4,
      'important': true,
      'style': 'predict',
      'pause_at': 20,
      'pause_question': _t(
        'نضاعف R. ماذا يحدث لزمن الشحن؟',
        'On double R. Le temps de charge ?',
        'We double R. What happens to the charging time?',
      ),
      'pause_options': [
        _t('يتضاعف', 'Il double', 'It doubles'),
        _t('ينقص للنصف', 'Il est divisé par 2', 'It halves'),
        _t('لا يتغير', 'Il ne change pas', 'No change'),
      ],
      'captions': [
        _t(
          'كلما كبرت المقاومة، قلّ التيار، فطال الشحن.',
          'Plus R est grande, plus le courant est faible : la charge est plus longue.',
          'The bigger R, the smaller the current: charging takes longer.',
        ),
      ],
      'keywords': [
        _t(
          'R أكبر ⇐ شحن أبطأ',
          'R plus grand ⇒ charge plus lente',
          'bigger R ⇒ slower charge',
        ),
      ],
      'script': [
        _t(
          'المكثفة تُشحن عبر الناقل الأومي.',
          'Le condensateur se charge à travers R.',
          'The capacitor charges through R.',
        ),
        _t(
          'ثابت الزمن τ = R·C يحدد السرعة.',
          'τ = R·C fixe la vitesse.',
          'τ = R·C sets the speed.',
        ),
        _t(
          'بعد 5τ نعتبر الشحن كاملًا.',
          'Après 5τ la charge est complète.',
          'After 5τ the charge is complete.',
        ),
      ],
      'frames': [
        _t('الدارة RC', 'Le circuit RC', 'The RC circuit'),
        _t('منحنى uC(t)', 'La courbe uC(t)', 'The uC(t) curve'),
        _t('قراءة τ', 'Lire τ', 'Reading τ'),
        _t('النظام الدائم', 'Régime permanent', 'Steady state'),
      ],
      'quiz': {
        'question': _t(
          'إذا ضاعفنا C، فإن τ:',
          'Si on double C, τ :',
          'If C doubles, τ:',
        ),
        'options': [
          _t('يتضاعف', 'double', 'doubles'),
          _t('ينقص', 'diminue', 'falls'),
        ],
        'correct': 0,
      },
    },
  ),
  ReelItem(
    id: 'v2',
    kind: ReelKind.video,
    subject: FSubject.svt,
    chapter: 1,
    cached: false,
    data: {
      'title': _t(
        'الترجمة في 40 ثانية',
        'La traduction en 40 s',
        'Translation in 40 seconds',
      ),
      'seconds': 40,
      'size_mb': 1.2,
      'captions': [
        _t(
          'الريبوزوم يقرأ الرامزات ويركّب السلسلة البيبتيدية.',
          'Le ribosome lit les codons et assemble la chaîne.',
          'The ribosome reads codons and builds the chain.',
        ),
      ],
      'keywords': [
        _t('رامزة ⇐ حمض أميني', 'codon ⇒ acide aminé', 'codon ⇒ amino acid'),
      ],
    },
  ),
];
