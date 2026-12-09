import 'package:flutter/widgets.dart';

/// Texts of the app frame: slow loading, empty Play tab, Reels fallback.
/// ar / fr / en like FhemtStrings (kept apart so other screens' strings
/// files are not touched). Every Arabic line has its meaning in English.
class ShellStrings {
  const ShellStrings(this.lang);

  final String lang;

  static ShellStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return ShellStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // NEEDS NATIVE CHECK: "This is taking longer than usual"
  String get slowTitle => _t(
    'يستغرق هذا وقتًا أطول من المعتاد',
    'Ça prend plus de temps que d’habitude',
    'This is taking longer than usual',
  );

  // NEEDS NATIVE CHECK: "Check your internet connection, then try again."
  String get slowBody => _t(
    'تحقّق من اتصالك بالإنترنت ثم أعد المحاولة.',
    'Vérifie ta connexion internet, puis réessaie.',
    'Check your internet connection, then try again.',
  );

  // "Try again" (same words as FhemtStrings.retry)
  String get tryAgain => _t('أعد المحاولة', 'Réessayer', 'Try again');

  // NEEDS NATIVE CHECK: "Games for this subject are coming soon"
  String get gamesSoon => _t(
    'ألعاب هذه المادة قادمة قريبًا',
    'Les jeux de cette matière arrivent bientôt',
    'Games for this subject are coming soon',
  );

  // NEEDS NATIVE CHECK: "Notify me"
  String get notifyMe => _t('نبّهني', 'Me prévenir', 'Notify me');

  // NEEDS NATIVE CHECK: "Done: we will tell you when they are ready"
  String get notifyDone => _t(
    'تمّ: سنخبرك عندما تكون جاهزة',
    'C’est noté : on te prévient quand ils sont prêts',
    'Done: we will tell you when they are ready',
  );

  // NEEDS NATIVE CHECK: "Nothing to review here yet"
  String get reelsEmptyTitle => _t(
    'لا شيء للمراجعة هنا بعد',
    'Rien à réviser ici pour l’instant',
    'Nothing to review here yet',
  );

  // NEEDS NATIVE CHECK: "Open a lesson in Study: its cards and questions
  // will appear here."
  String get reelsEmptyBody => _t(
    'افتح درسًا في «الدراسة»: ستظهر بطاقاته وأسئلته هنا.',
    'Ouvre une leçon dans « Étudier » : ses cartes et ses questions apparaîtront ici.',
    'Open a lesson in Study: its cards and questions will appear here.',
  );

  // NEEDS NATIVE CHECK: "Go to Study"
  String get goStudy =>
      _t('اذهب إلى الدراسة', 'Aller à Étudier', 'Go to Study');

  // NEEDS NATIVE CHECK: "You have seen everything for now. More in Study."
  String get reelsEnd => _t(
    'شاهدت كل شيء الآن. المزيد في «الدراسة».',
    'Tu as tout vu pour l’instant. La suite dans « Étudier ».',
    'You have seen everything for now. More in Study.',
  );

  // NEEDS NATIVE CHECK: "Question" (label on a question reel)
  String get reelQuestion => _t('سؤال', 'Question', 'Question');

  // NEEDS NATIVE CHECK: "Start again" (end of the Reels feed)
  String get reelsStartAgain =>
      _t('ابدأ من جديد', 'Recommencer', 'Start again');

  // NEEDS NATIVE CHECK: "Saved" (the answer is kept on the phone)
  String get reelAnswerSaved => _t('تمّ الحفظ', 'Enregistré', 'Saved');

  // NEEDS NATIVE CHECK: "Next" (button to the next reel)
  String get reelNext => _t('التالي', 'Suivant', 'Next');

  // NEEDS NATIVE CHECK: "Explanation"
  String get reelExplanation => _t('الشرح', 'Explication', 'Explanation');
}
