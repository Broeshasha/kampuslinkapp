import 'package:flutter/widgets.dart';

/// Texts of the new Home (Home v2 part 2: shelves, chips, hero, ⋯ menu).
/// ar / fr / en like PlayStrings, kept apart so other screens' strings
/// files are not touched. Every Arabic line has its English meaning.
/// Simple school Fusha with Algerian school words (no dialect).
/// ALL NEW STRINGS HERE: NEEDS NATIVE CHECK.
class HomeStrings {
  const HomeStrings(this.lang);

  final String lang;

  static HomeStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return HomeStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ---------------------------------------------------------------- chips
  // NEEDS NATIVE CHECK: "For you"
  String get chipForYou => _t('لك', 'Pour toi', 'For you');

  // NEEDS NATIVE CHECK: "5 min" (only things that take 5 minutes or less)
  String get chipFiveMin => _t('5 دقائق', '5 min', '5 min');

  // -------------------------------------------------------- shelf titles
  // NEEDS NATIVE CHECK: "Today's plan"
  String get todaysPlan => _t('خطة اليوم', 'Plan du jour', 'Today’s plan');

  // NEEDS NATIVE CHECK: "Quick picks" (literally "quick choices")
  String get quickPicks => _t('اختيارات سريعة', 'Accès rapide', 'Quick picks');

  // NEEDS NATIVE CHECK: "2-minute cards" (literally "cards of two minutes")
  String get twoMinCards =>
      _t('بطاقات الدقيقتين', 'Cartes de 2 minutes', '2-minute cards');

  // NEEDS NATIVE CHECK: "Fix your mistakes" (literally "correct your mistakes")
  String get fixMistakes => _t('صحّح أخطاءك', 'Corrige tes erreurs', 'Fix your mistakes');

  // NEEDS NATIVE CHECK: "Continue" (pick up where you stopped)
  String get continueShelf => _t('واصل من حيث توقفت', 'Reprendre', 'Continue');

  // NEEDS NATIVE CHECK: "Ready to learn" (new lessons you can start)
  String get readyToLearn => _t('جاهز للتعلّم', 'Prêt à apprendre', 'Ready to learn');

  // NEEDS NATIVE CHECK: "Review before you forget"
  String get reviewSoon =>
      _t('راجع قبل أن تنسى', 'Révise avant d’oublier', 'Review before you forget');

  // NEEDS NATIVE CHECK: "Tonight"
  String get tonight => _t('الليلة', 'Ce soir', 'Tonight');

  // NEEDS NATIVE CHECK: "Your subjects" (bac readiness per subject)
  String get yourSubjects => _t('موادّك', 'Tes matières', 'Your subjects');

  // NEEDS NATIVE CHECK: "Bac papers of my stream" (شعبة = stream)
  String get bacPapers =>
      _t('مواضيع البكالوريا لشعبتي', 'Sujets du bac de ma filière', 'Bac papers for my stream');

  // NEEDS NATIVE CHECK: "Your channels"
  String get yourChannels => _t('قنواتك', 'Tes chaînes', 'Your channels');

  // NEEDS NATIVE CHECK: "Friends and league"
  String get friendsLeague => _t('الأصدقاء والدوري', 'Amis et ligue', 'Friends and league');

  // NEEDS NATIVE CHECK: "Saved" (things you saved)
  String get saved => _t('المحفوظات', 'Enregistrés', 'Saved');

  // NEEDS NATIVE CHECK: "Highlights" (the spotlight carousel shelf)
  String get highlights => _t('أبرز ما اليوم', 'À la une', 'Highlights');

  // -------------------------------------------------------------- buttons
  // NEEDS NATIVE CHECK: "See all"
  String get seeAll => _t('عرض الكل', 'Tout voir', 'See all');

  // NEEDS NATIVE CHECK: "Play all" (opens all the cards / questions in a row)
  String get playAll => _t('شغّل الكل', 'Tout lancer', 'Play all');

  // NEEDS NATIVE CHECK: "Start"
  String get start => _t('ابدأ', 'Commencer', 'Start');

  // NEEDS NATIVE CHECK: "Continue" (button)
  String get continueBtn => _t('واصل', 'Continuer', 'Continue');

  // NEEDS NATIVE CHECK: "More" (the ⋯ button's spoken label)
  String get more => _t('المزيد', 'Plus', 'More');

  // ----------------------------------------------------------------- hero
  // NEEDS NATIVE CHECK: "5 bac questions" (today's challenge, Daily 5)
  String get heroDaily5 =>
      _t('5 أسئلة بمستوى البكالوريا', '5 questions niveau bac', '5 bac-level questions');

  // NEEDS NATIVE CHECK: "About N min" (time it takes)
  String aboutMin(int n) => _t('حوالي $n د', 'Environ $n min', 'About $n min');

  // NEEDS NATIVE CHECK: "N min" (short)
  String min(int n) => _t('$n د', '$n min', '$n min');

  // NEEDS NATIVE CHECK: "Step 2 of 5"
  String step(int done, int total) =>
      _t('الخطوة $done من $total', 'Étape $done sur $total', 'Step $done of $total');

  // NEEDS NATIVE CHECK: "Done for today"
  String get doneToday => _t('أنهيت خطة اليوم', 'Fini pour aujourd’hui', 'Done for today');

  // NEEDS NATIVE CHECK: "Bonus: 1 minute of cards"
  String get bonusCards =>
      _t('إضافي: دقيقة من البطاقات', 'Bonus : 1 minute de cartes', 'Bonus: 1 min of cards');

  // NEEDS NATIVE CHECK: "Night Battle at 20:30" (tonight's game)
  String nbAt(String time) =>
      _t('معركة الليل على الساعة $time', 'Bataille de nuit à $time', 'Night Battle at $time');

  // -------------------------------------------------------- quick picks
  // NEEDS NATIVE CHECK: "Level N" (game level)
  String level(int n) => _t('المستوى $n', 'Niveau $n', 'Level $n');

  // NEEDS NATIVE CHECK: "Quick match vs the bot" (always says bot)
  String get botMatch => _t('مباراة ضدّ الروبوت', 'Match contre le bot', 'Match vs the bot');

  // NEEDS NATIVE CHECK: "Today's cards"
  String get todaysCards => _t('بطاقات اليوم', 'Cartes du jour', 'Today’s cards');

  // NEEDS NATIVE CHECK: "Review set" (10 minutes of review cards)
  String get reviewSet => _t('جلسة مراجعة', 'Séance de révision', 'Review set');

  // NEEDS NATIVE CHECK: "Challenge a friend"
  String get challengeFriend => _t('تحدَّ صديقًا', 'Défie un ami', 'Challenge a friend');

  // NEEDS NATIVE CHECK: "Worlds" (the game map of a subject)
  String get worlds => _t('العوالم', 'Mondes', 'Worlds');

  // NEEDS NATIVE CHECK: "All subjects"
  String get allSubjects => _t('كل المواد', 'Toutes les matières', 'All subjects');

  // NEEDS NATIVE CHECK: "Night Battle"
  String get nightBattle => _t('معركة الليل', 'Bataille de nuit', 'Night Battle');

  // ----------------------------------------------------------- ⋯ menu
  // NEEDS NATIVE CHECK: "Save"
  String get menuSave => _t('احفظ', 'Enregistrer', 'Save');

  // NEEDS NATIVE CHECK: "Remove from saved"
  String get menuUnsave => _t('أزِل من المحفوظات', 'Retirer des enregistrés', 'Remove from saved');

  // NEEDS NATIVE CHECK: "Not now" (hide it for a week)
  String get menuNotNow => _t('ليس الآن', 'Pas maintenant', 'Not now');

  // NEEDS NATIVE CHECK: "Hidden for a week"
  String get hiddenWeek => _t('أُخفي لمدة أسبوع', 'Masqué pour une semaine', 'Hidden for a week');

  // NEEDS NATIVE CHECK: "Saved" (toast)
  String get savedToast => _t('تم الحفظ', 'Enregistré', 'Saved');

  // NEEDS NATIVE CHECK: "Removed from saved"
  String get unsavedToast => _t('أُزيل من المحفوظات', 'Retiré des enregistrés', 'Removed from saved');

  // NEEDS NATIVE CHECK: "N new" (unread posts in a channel)
  String unread(int n) => _t('$n جديد', '$n nouveau${n > 1 ? 'x' : ''}', '$n new');
}
