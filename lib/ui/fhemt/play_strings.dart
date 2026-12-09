import 'package:flutter/widgets.dart';

/// Texts of the Play tab, the resume bar and the cards offers (Home v2,
/// brief A + B). ar / fr / en like FhemtStrings, kept apart so other
/// screens' strings files are not touched. Every Arabic line has its
/// meaning in English. Simple school Fusha (no dialect words).
class PlayStrings {
  const PlayStrings(this.lang);

  final String lang;

  static PlayStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return PlayStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ------------------------------------------------------------ Play tab
  // NEEDS NATIVE CHECK: العب = "Play" (page title)
  String get title => _t('العب', 'Jouer', 'Play');

  // NEEDS NATIVE CHECK: "Quick match" (one game against the bot)
  String get quickMatch => _t('مباراة سريعة', 'Match rapide', 'Quick match');

  // NEEDS NATIVE CHECK: "Against the Fhemt bot" (always says it is a bot)
  String get vsBot => _t(
    'ضدّ روبوت فهمت',
    'Contre le bot Fhemt',
    'Against the Fhemt bot',
  );

  // NEEDS NATIVE CHECK: "Play" (button)
  String get playNow => _t('العب الآن', 'Jouer', 'Play now');

  // NEEDS NATIVE CHECK: "Worlds of each subject"
  String get worlds => _t('عوالم كل مادة', 'Mondes par matière', 'Worlds by subject');

  // NEEDS NATIVE CHECK: "Play with friends"
  String get friends => _t('العب مع أصدقائك', 'Jouer avec tes amis', 'Play with friends');

  // NEEDS NATIVE CHECK: "Tonight" (Night Battle section)
  String get tonight => _t('الليلة', 'Ce soir', 'Tonight');

  // NEEDS NATIVE CHECK: "League" (the weekly division)
  String get league => _t('الدوري', 'Ligue', 'League');

  // NEEDS NATIVE CHECK: "Games are coming soon"
  String get soonTitle => _t(
    'الألعاب قادمة قريبًا',
    'Les jeux arrivent bientôt',
    'Games are coming soon',
  );

  // NEEDS NATIVE CHECK: "Meanwhile, study a lesson in Study."
  String get soonBody => _t(
    'في انتظار ذلك، ادرس درسًا في «الدراسة».',
    'En attendant, étudie une leçon dans « Étudier ».',
    'Meanwhile, study a lesson in Study.',
  );

  // ---------------------------------------------------------- Resume bar
  // NEEDS NATIVE CHECK: واصل = "Continue"
  String get resume => _t('واصل', 'Reprendre', 'Continue');

  // NEEDS NATIVE CHECK: "Lesson" / "Game" / "Cards" (what is resumed)
  String get kindLesson => _t('درس', 'Leçon', 'Lesson');
  String get kindGame => _t('لعبة', 'Jeu', 'Game');
  String get kindCards => _t('بطاقات', 'Cartes', 'Cards');

  // NEEDS NATIVE CHECK: "Today's cards" (the daily cards feed)
  String get todaysCards => _t('بطاقات اليوم', 'Cartes du jour', 'Today’s cards');

  // NEEDS NATIVE CHECK: "Hide" (closes the resume bar)
  String get hide => _t('إخفاء', 'Masquer', 'Hide');

  // ------------------------------------------------------- Cards offers
  // NEEDS NATIVE CHECK: "Swipe cards" (Study: cards of a subject / chapter)
  String get swipeCards => _t('تصفّح البطاقات', 'Cartes à swiper', 'Swipe cards');

  // NEEDS NATIVE CHECK: "Lock it in: 1 minute of cards?" (after a game or
  // a lesson; literally "Fix what you learned: a minute of cards?")
  String get lockItIn => _t(
    'ثبّت ما تعلّمته: دقيقة من البطاقات؟',
    'Ancre-le : 1 minute de cartes ?',
    'Lock it in: 1 min of cards?',
  );
}
