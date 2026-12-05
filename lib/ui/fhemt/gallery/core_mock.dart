// Gallery-only sample questions for the first match and «تحدي اليوم».
// Real questions come from the reviewed banks / the content factory's
// daily queue. Arabic = Fusha, NEEDS NATIVE CHECK; fr / en = meaning.

import '../core/core_loop.dart';
import '../tokens.dart';

String _t(String lang, String ar, String fr, String en) => switch (lang) {
  'ar' => ar,
  'fr' => fr,
  _ => en,
};

/// 5 easy SE questions (one per main subject) for the first match.
List<GameQuestion> mockFirstMatch(String lang) => [
  GameQuestion(
    subject: FSubject.svt,
    question: _t(
      lang,
      'أين يتم تركيب البروتين في الخلية؟',
      'Où se fait la synthèse des protéines ?',
      'Where are proteins made in the cell?',
    ),
    options: [
      _t(lang, 'في الريبوزومات', 'Dans les ribosomes', 'In the ribosomes'),
      _t(
        lang,
        'في النواة فقط',
        'Seulement dans le noyau',
        'Only in the nucleus',
      ),
      _t(lang, 'في الغشاء', 'Dans la membrane', 'In the membrane'),
    ],
    correct: 0,
  ),
  GameQuestion(
    subject: FSubject.physics,
    question: _t(
      lang,
      'وحدة سعة المكثفة هي:',
      "L'unité de la capacité est :",
      'The unit of capacitance is:',
    ),
    options: const ['F', 'Ω', 'H'],
    correct: 0,
  ),
  GameQuestion(
    subject: FSubject.chemistry,
    question: _t(
      lang,
      'المتفاعل المحد هو المتفاعل الذي:',
      'Le réactif limitant est celui qui :',
      'The limiting reactant is the one that:',
    ),
    options: [
      _t(
        lang,
        'يُستهلك كليًا أولًا',
        'est consommé en premier',
        'runs out first',
      ),
      _t(lang, 'يبقى في النهاية', 'reste à la fin', 'is left at the end'),
      _t(lang, 'لا يتفاعل', 'ne réagit pas', 'does not react'),
    ],
    correct: 0,
  ),
  GameQuestion(
    subject: FSubject.maths,
    question: _t(
      lang,
      'مشتقة الدالة \u2066x ↦ eˣ\u2069 هي:',
      'La dérivée de x ↦ eˣ est :',
      'The derivative of x ↦ eˣ is:',
    ),
    options: const ['eˣ', 'x·eˣ', '1/x'],
    correct: 0,
  ),
  GameQuestion(
    subject: FSubject.physics,
    question: _t(
      lang,
      'ثابت الزمن لثنائي القطب RC هو:',
      'La constante de temps du dipôle RC est :',
      'The time constant of an RC circuit is:',
    ),
    options: const ['τ = R·C', 'τ = R/C', 'τ = R + C'],
    correct: 0,
  ),
];

/// A day of «تحدي اليوم»: real-bac-style questions with solutions and the
/// lesson to review.
List<GameQuestion> mockDaily5(String lang) => [
  GameQuestion(
    subject: FSubject.chemistry,
    year: 2023,
    question: _t(
      lang,
      'زمن نصف التفاعل \u2066t½\u2069 هو الزمن اللازم لـ:',
      'Le temps de demi-réaction t½ est le temps pour que :',
      'The half-reaction time t½ is the time needed for:',
    ),
    options: [
      _t(
        lang,
        'استهلاك نصف المتفاعل المحد',
        'consommer la moitié du réactif limitant',
        'half the limiting reactant to be used',
      ),
      _t(
        lang,
        'بلوغ التقدم نصف قيمته النهائية',
        "l'avancement atteint la moitié de sa valeur finale",
        'the advancement to reach half its final value',
      ),
      _t(
        lang,
        'انتهاء نصف التجربة',
        "la moitié de l'expérience",
        'half of the experiment',
      ),
    ],
    correct: 1,
    solution: _t(
      lang,
      'بالتعريف: \u2066x(t½) = x_f / 2\u2069. نقرأ \u2066x_f/2\u2069 على المنحنى ثم نسقط على محور الزمن.',
      'Par définition x(t½) = x_f / 2 : on lit x_f/2 sur la courbe puis on projette sur l’axe du temps.',
      'By definition x(t½) = x_f / 2: read x_f/2 on the curve and drop to the time axis.',
    ),
    lessonTitle: _t(
      lang,
      'زمن نصف التفاعل',
      'Le temps de demi-réaction',
      'Half-reaction time',
    ),
  ),
  GameQuestion(
    subject: FSubject.physics,
    year: 2022,
    question: _t(
      lang,
      'عند \u2066t = 5τ\u2069، المكثفة:',
      'À t = 5τ, le condensateur est :',
      'At t = 5τ, the capacitor is:',
    ),
    options: [
      _t(
        lang,
        'مشحونة كليًا تقريبًا',
        'presque entièrement chargé',
        'almost fully charged',
      ),
      _t(lang, 'مشحونة بالنصف', 'à moitié chargé', 'half charged'),
      _t(lang, 'فارغة', 'vide', 'empty'),
    ],
    correct: 0,
    solution: _t(
      lang,
      '\u2066uC(5τ) = E(1 − e⁻⁵) ≈ 0.99E\u2069: نعتبر أن النظام الدائم يتحقق بعد 5τ.',
      'uC(5τ) = E(1 − e⁻⁵) ≈ 0,99E : régime permanent après 5τ.',
      'uC(5τ) = E(1 − e⁻⁵) ≈ 0.99E: steady state after 5τ.',
    ),
    lessonTitle: _t(
      lang,
      'شحن المكثفة عبر ناقل أومي',
      'Charge à travers un conducteur ohmique',
      'Charging through a resistor',
    ),
  ),
  GameQuestion(
    subject: FSubject.maths,
    year: 2021,
    question: _t(
      lang,
      'نهاية \u2066eˣ\u2069 عندما يؤول x إلى \u2066−∞\u2069 هي:',
      'La limite de eˣ quand x tend vers −∞ est :',
      'The limit of eˣ as x → −∞ is:',
    ),
    options: const ['0', '1', '+∞'],
    correct: 0,
    solution: _t(
      lang,
      'الدالة الأسية موجبة وتتناقص نحو 0 عند \u2066−∞\u2069.',
      "L'exponentielle est positive et tend vers 0 en −∞.",
      'The exponential is positive and tends to 0 at −∞.',
    ),
    lessonTitle: _t(
      lang,
      'الدالة الأسية: النهايات',
      'Exponentielle : limites',
      'Exponential: limits',
    ),
  ),
  GameQuestion(
    subject: FSubject.svt,
    year: 2023,
    question: _t(
      lang,
      'الإنزيم بروتين يعمل كـ:',
      "Une enzyme est une protéine qui agit comme :",
      'An enzyme is a protein that acts as a:',
    ),
    options: [
      _t(lang, 'وسيط حيوي', 'catalyseur biologique', 'biological catalyst'),
      _t(lang, 'هرمون', 'hormone', 'hormone'),
      _t(lang, 'مصدر للطاقة', "source d'énergie", 'source of energy'),
    ],
    correct: 0,
    solution: _t(
      lang,
      'الإنزيم يسرّع التفاعل دون أن يُستهلك، وهو نوعي لمادة التفاعل.',
      "L'enzyme accélère la réaction sans être consommée ; elle est spécifique.",
      'The enzyme speeds up the reaction without being used up, and is specific.',
    ),
    lessonTitle: _t(lang, 'الإنزيمات', 'Les enzymes', 'Enzymes'),
  ),
  GameQuestion(
    subject: FSubject.physics,
    year: 2020,
    question: _t(
      lang,
      'في التحول النووي، الإشعاع \u2066β⁻\u2069 هو انبعاث:',
      'La radioactivité β⁻ émet :',
      'β⁻ decay emits:',
    ),
    options: [
      _t(lang, 'إلكترون', 'un électron', 'an electron'),
      _t(lang, 'بوزيترون', 'un positon', 'a positron'),
      _t(lang, 'نواة هيليوم', "un noyau d'hélium", 'a helium nucleus'),
    ],
    correct: 0,
    solution: _t(
      lang,
      'في \u2066β⁻\u2069 يتحول نوترون إلى بروتون وينبعث إلكترون.',
      'En β⁻, un neutron devient un proton et un électron est émis.',
      'In β⁻, a neutron turns into a proton and an electron is emitted.',
    ),
    lessonTitle: _t(
      lang,
      'التحولات النووية',
      'Transformations nucléaires',
      'Nuclear transformations',
    ),
  ),
];
