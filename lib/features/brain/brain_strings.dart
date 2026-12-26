import 'package:flutter/widgets.dart';

/// Texts of Brain V1 stage 2 (plan card, session, placement, skill map,
/// recap, notes). ar / fr / en like HomeStrings. Every Arabic line has its
/// English meaning. Simple school Fusha (no dialect).
/// ALL STRINGS HERE: NEEDS NATIVE CHECK (ar + fr).
/// Never: a countdown in days, "you'll lose", a comparison, a score.
class BrainStrings {
  const BrainStrings(this.lang);

  final String lang;

  static BrainStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return BrainStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ---------------------------------------------------------------- plan card
  // "Today's plan"
  String get todaysPlan => _t('خطة اليوم', 'Plan du jour', 'Today’s plan');

  // "Finish line: 15 min"
  String finishLine(int m) => _t('خط النهاية: $m دقيقة', 'Ligne d’arrivée : $m min', 'Finish line: $m min');

  // "How long today?" (the small time sheet)
  String get howLong => _t('كم من الوقت اليوم؟', 'Combien de temps aujourd’hui ?', 'How long today?');

  // "10 min"
  String minutes(int m) => _t('$m دقيقة', '$m min', '$m min');

  // "Change the time"
  String get changeTime => _t('غيّر المدة', 'Changer la durée', 'Change the time');

  // "Review"
  String get blockReview => _t('مراجعة', 'Révision', 'Review');

  // "New: <skill>"
  String blockLearn(String skill) => _t('جديد: $skill', 'Nouveau : $skill', 'New: $skill');

  // "Something new"
  String get blockLearnPlain => _t('شيء جديد', 'Quelque chose de nouveau', 'Something new');

  // "Practice (optional)"
  String get blockPractice => _t('تمرّن (اختياري)', 'Entraînement (facultatif)', 'Practice (optional)');

  // "About 23 weeks to the bac"
  String bacWeeks(int w) => _t('حوالي $w أسبوعًا قبل البكالوريا', 'Environ $w semaines avant le bac', 'About $w weeks to the bac');

  // Bac mode (the last 2 weeks, advisor 17 Dec evening): "Bac time: reviews and calm practice."
  // Calm, NO number: never a countdown, a number of days or pressure.
  String get bacMode => _t(
    'وقت البكالوريا: مراجعة وتمرّن بهدوء.',
    'C’est le moment du bac : révisions et entraînement au calme.',
    'Bac time: reviews and calm practice.',
  );

  // "Practise a past bac paper" (bac mode, optional: opens the module's past papers)
  String get pastPaper => _t('تمرّن على موضوع بكالوريا سابق', 'S’entraîner sur un sujet du bac', 'Practise a past bac paper');

  // "(estimated date, 2027)"
  String get bacEstimate => _t('(تاريخ تقديري، 2027)', '(date estimée, 2027)', '(estimated date, 2027)');

  // "Hide"
  String get hide => _t('إخفاء', 'Masquer', 'Hide');

  // "Start"
  String get start => _t('ابدأ', 'Commencer', 'Start');

  // "Done for today"
  String get doneForToday => _t('انتهيت لليوم', 'Fini pour aujourd’hui', 'Done for today');

  // "Nice work. That was today's plan."
  String get doneBody => _t('عمل جميل. هذه كانت خطة اليوم.', 'Beau travail. C’était le plan du jour.', 'Nice work. That was today’s plan.');

  // "A bit more (5 min)"
  String get aBitMore => _t('قليلًا بعد (5 دقائق)', 'Encore un peu (5 min)', 'A bit more (5 min)');

  // "Back to Home"
  String get backHome => _t('العودة إلى الرئيسية', 'Retour à l’accueil', 'Back to Home');

  // "Stop for now"
  String get stopForNow => _t('توقّف الآن', 'Arrêter pour l’instant', 'Stop for now');

  // ------------------------------------------------------------------ session
  // "Hint"
  String get hint => _t('تلميح', 'Indice', 'Hint');

  // "Key idea"
  String get keyIdea => _t('الفكرة الأساسية', 'L’idée clé', 'Key idea');

  // "Worked example"
  String get workedExample => _t('مثال محلول', 'Exemple corrigé', 'Worked example');

  // "Answer"
  String get answer => _t('الجواب', 'Réponse', 'Answer');

  // "Got it"
  String get gotIt => _t('فهمت', 'Compris', 'Got it');

  // "Next"
  String get next => _t('التالي', 'Suivant', 'Next');

  // "Show the answer"
  String get showAnswer => _t('أظهر الجواب', 'Voir la réponse', 'Show the answer');

  // "I knew it" / "Not yet"
  String get knewIt => _t('كنت أعرفها', 'Je savais', 'I knew it');
  String get notYet => _t('ليس بعد', 'Pas encore', 'Not yet');

  // "A common mix-up"
  String get mixUp => _t('خلط شائع', 'Une confusion fréquente', 'A common mix-up');

  // "Remember"
  String get remember => _t('تذكّر', 'Retiens', 'Remember');

  // "We'll come back to this tomorrow."
  String get restLine => _t('سنعود إلى هذا غدًا.', 'On y reviendra demain.', 'We’ll come back to this tomorrow.');

  // ---------------------------------------------------------------- placement
  // "Find your level"
  String get placementTitle => _t('اعرف مستواك', 'Trouve ton niveau', 'Find your level');

  // "10 short questions to start you at the right place. No score."
  String get placementIntro => _t(
    '10 أسئلة قصيرة لنبدأ معك من المكان المناسب. بدون نقاط.',
    '10 petites questions pour commencer au bon endroit. Pas de note.',
    '10 short questions to start you at the right place. No score.',
  );

  // "Want us to find your level? 10 quick questions."
  String get placementOffer => _t(
    'هل تريد أن نعرف مستواك؟ 10 أسئلة سريعة.',
    'On trouve ton niveau ? 10 questions rapides.',
    'Want us to find your level? 10 quick questions.',
  );

  // "Let's go"
  String get letsGo => _t('هيا بنا', 'C’est parti', 'Let’s go');

  // "Not now"
  String get notNow => _t('ليس الآن', 'Pas maintenant', 'Not now');

  // "Skip, I'll start normally"
  String get skipStart => _t('تخطَّ، سأبدأ عاديًا', 'Passer, je commence normalement', 'Skip, I’ll start normally');

  // "We'll start you here"
  String get startHere => _t('سنبدأ معك من هنا', 'On commence ici', 'We’ll start you here');

  // "Your plan now starts at a level that fits you."
  String get startHereBody => _t(
    'خطتك تبدأ الآن من مستوى يناسبك.',
    'Ton plan commence maintenant à un niveau fait pour toi.',
    'Your plan now starts at a level that fits you.',
  );

  // "New term: check your level again"
  String get recheck => _t('فصل جديد: راجع مستواك من جديد', 'Nouveau trimestre : revois ton niveau', 'New term: check your level again');

  // "Level check"
  String get levelCheck => _t('معرفة المستوى', 'Test de niveau', 'Level check');

  // "Question 3 of 10" is NOT shown (no counting pressure): a thin bar only.

  // ---------------------------------------------------------------- skill map
  // "Skill map"
  String get skillMap => _t('خريطة المهارات', 'Carte des compétences', 'Skill map');

  // "New" / "Learning" / "Getting there" / "Solid"
  String get levelNew => _t('جديدة', 'Nouvelle', 'New');
  String get levelLearning => _t('أتعلّمها', 'J’apprends', 'Learning');
  String get levelGetting => _t('أقترب', 'Presque', 'Getting there');
  String get levelSolid => _t('متمكّن', 'Solide', 'Solid');

  // "Ready to learn"
  String get readyToLearn => _t('جاهزة للتعلّم', 'Prête à apprendre', 'Ready to learn');

  // NEEDS NATIVE CHECK: "Start here: every answer helps build your plan."
  // (skill map, session and level check with nothing to show yet)
  String get startHereLine => _t(
    'ابدأ من هنا: كل إجابة تساعد في بناء خطتك.',
    'Commence ici : chaque réponse aide à construire ton plan.',
    'Start here: every answer helps build your plan.',
  );

  // NEEDS NATIVE CHECK: "Start the first lesson"
  String get firstLesson => _t('ابدأ الدرس الأول', 'Commencer la première leçon', 'Start the first lesson');

  // ---------------------------------------------------------------- recap + notes
  // "You got 3 right."
  String recapRight(int x) => _t('أجبت إجابة صحيحة على $x.', 'Tu as eu $x bonnes réponses.', 'You got $x right.');

  // "Tomorrow's plan includes <skill> again."
  String recapPromise(String skill) => _t(
    'خطة الغد تتضمن «$skill» مرة أخرى.',
    'Le plan de demain reprend « $skill ».',
    'Tomorrow’s plan includes $skill again.',
  );

  // "You've got <skill> now."
  String noteSolid(String skill) => _t('لقد تمكّنت من «$skill».', 'Tu maîtrises « $skill » maintenant.', 'You’ve got $skill now.');

  // "That mistake about <topic> hasn't come back for a week."
  String noteMistake(String topic) => _t(
    'ذلك الخطأ حول «$topic» لم يتكرر منذ أسبوع.',
    'L’erreur sur « $topic » n’est pas revenue depuis une semaine.',
    'That mistake about $topic hasn’t come back for a week.',
  );

  // "Your plan is built for <stream>."
  String notePlanStream(String stream) => _t('خطتك مبنية لشعبة $stream.', 'Ton plan est fait pour la filière $stream.', 'Your plan is built for $stream.');

  // ------------------------------------------------- bad day + longer plan
  // Spec 10.4 (advisor 17 Dec) done_calm, after the title "Done for today.":
  // "Some of this was hard, and you kept going. Tomorrow's plan picks up from here."
  // Never a score, a number, guilt or a comparison.
  String get doneCalm => _t(
    'كان بعض هذا صعبًا، وواصلت رغم ذلك. خطة الغد تنطلق من هنا.',
    'Certaines choses étaient difficiles, et tu as continué. Le plan de demain reprend à partir d’ici.',
    'Some of this was hard, and you kept going. Tomorrow’s plan picks up from here.',
  );

  // "Want a longer plan today?" (optional, at most once a week: planner.dart longerOffer)
  String get longerOffer => _t('هل تريد خطة أطول اليوم؟', 'Un plan plus long aujourd’hui ?', 'Want a longer plan today?');

  // "Make it longer"
  String get makeLonger => _t('اجعلها أطول', 'Rallonger', 'Make it longer');
}
