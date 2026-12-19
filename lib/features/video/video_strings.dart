import 'package:flutter/widgets.dart';

/// Texts of the videos (phase D). ar / fr / en like BrainStrings. Every
/// Arabic line has its English meaning above it. Simple school Fusha.
/// ALL STRINGS HERE: NEEDS NATIVE CHECK (ar + fr).
/// Never: likes, views, counts of other students, streaks, "don't stop".
class VideoStrings {
  const VideoStrings(this.lang);

  final String lang;

  static VideoStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return VideoStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // "Videos"
  String get videos => _t('فيديوهات', 'Vidéos', 'Videos');

  // "Cards" (the swipe cards, the Reels tab before videos)
  String get cards => _t('بطاقات', 'Cartes', 'Cards');

  // "Chapter video"
  String get chapterVideo => _t('فيديو الفصل', 'Vidéo du chapitre', 'Chapter video');

  // "A video for you"
  String get forYou => _t('فيديو لك', 'Une vidéo pour toi', 'A video for you');

  // "Watch why (30s)"
  String get watchWhy => _t('شاهد السبب (30 ثا)', 'Voir pourquoi (30 s)', 'Watch why (30s)');

  // "Practice this"
  String get practiceThis => _t('تدرّب على هذا', 'Je m’entraîne', 'Practice this');

  // "Practice 5 questions"
  String get practice5 => _t('تدرّب على 5 أسئلة', 'S’entraîner sur 5 questions', 'Practice 5 questions');

  // "Nice session 👏 Practice 5 questions?"
  String get breakTitle => _t('جلسة رائعة 👏 هل تتدرّب على 5 أسئلة؟', 'Belle séance 👏 On s’entraîne sur 5 questions ?',
      'Nice session 👏 Practice 5 questions?');

  // "Keep watching"
  String get keepWatching => _t('أكمل المشاهدة', 'Continuer à regarder', 'Keep watching');

  // "It is late. Rest well: sleep helps you remember what you learned."
  String get restLine => _t('الوقت متأخر. ارتح جيدًا: النوم يساعدك على تذكّر ما تعلّمته.',
      'Il est tard. Repose-toi : le sommeil aide à retenir ce que tu as appris.',
      'It is late. Rest well: sleep helps you remember what you learned.');

  // "Sound on" / "Sound off"
  String get soundOn => _t('تشغيل الصوت', 'Activer le son', 'Sound on');
  String get soundOff => _t('كتم الصوت', 'Couper le son', 'Sound off');

  // "Captions"
  String get captions => _t('الترجمة النصية', 'Sous-titres', 'Captions');

  // "Speed"
  String get speed => _t('السرعة', 'Vitesse', 'Speed');

  // "Watch again"
  String get replay => _t('شاهد مرة أخرى', 'Revoir', 'Watch again');

  // "This video cannot play right now. Check your internet."
  String get cannotPlay => _t('لا يمكن تشغيل هذا الفيديو الآن. تحقّق من الإنترنت.',
      'Cette vidéo ne peut pas être lue maintenant. Vérifie ta connexion.',
      'This video cannot play right now. Check your internet.');

  // "No videos yet for your subjects."
  String get noVideos => _t('لا توجد فيديوهات لموادك بعد.', 'Pas encore de vidéos pour tes matières.',
      'No videos yet for your subjects.');

  // "You have seen all the videos for now. Well done."
  String get allSeen => _t('شاهدت كل الفيديوهات حاليًا. أحسنت.', 'Tu as vu toutes les vidéos pour l’instant. Bravo.',
      'You have seen all the videos for now. Well done.');

  // "Question 2 of 5"
  String questionOf(int i, int n) => _t('السؤال $i من $n', 'Question $i sur $n', 'Question $i of $n');

  // "Next"
  String get next => _t('التالي', 'Suivant', 'Next');

  // "Done"
  String get done => _t('انتهى', 'Terminé', 'Done');

  // "3 of 5 right. Good work."
  String practiceResult(int right, int total) =>
      _t('$right من $total صحيحة. عمل جيد.', '$right sur $total justes. Bon travail.', '$right of $total right. Good work.');

  // "No questions for this skill on your phone yet."
  String get noQuestions => _t('لا توجد أسئلة لهذه المهارة على هاتفك بعد.',
      'Pas encore de questions pour cette compétence sur ton téléphone.',
      'No questions for this skill on your phone yet.');

  // "Clear video cache"
  String get clearCache => _t('مسح ذاكرة الفيديو المؤقتة', 'Vider le cache vidéo', 'Clear video cache');

  // "Videos you watched are kept for a while so they start fast. 37 MB now."
  String cacheInfo(int mb) => _t('نحتفظ بالفيديوهات التي شاهدتها لفترة لتبدأ بسرعة. الحجم الآن $mb م.ب.',
      'Les vidéos regardées sont gardées un moment pour démarrer vite. $mb Mo maintenant.',
      'Videos you watched are kept for a while so they start fast. $mb MB now.');

  // "Video cache cleared"
  String get cacheCleared => _t('تم مسح ذاكرة الفيديو المؤقتة', 'Cache vidéo vidé', 'Video cache cleared');
}
