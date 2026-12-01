import 'package:flutter/widgets.dart';

/// Phase 2 texts until each screen moves them into the ARB files.
///
/// HOW TO READ THIS FILE (for the founder): every text is
/// `_t(Arabic, French, English)`. The English is the meaning of the Arabic.
/// Where the Arabic says something a bit different, a comment gives the
/// literal meaning.
///
/// ARABIC RULES (docs/claude/ARABIC_GLOSSARY.md):
/// - Simple Fusha by default, with official Algerian school words
///   (شعبة، بكالوريا، القسم، حصة...).
/// - Darija ONLY where Algerian use was confirmed online, marked [DARIJA]
///   (today: صعيبة). They stay
///   "needs native check" until the Algerian reviewer signs them off.
/// - ALL Arabic here: NEEDS NATIVE CHECK.
/// - Numbers are always Western digits.
class FhemtStrings {
  const FhemtStrings(this.lang);

  /// 'ar', 'fr' or 'en'.
  final String lang;

  static FhemtStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return FhemtStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  /// Arabic "N days" with the right noun form: 1 يوم واحد, 2 يومان,
  /// 3-10 أيام, 11+ يومًا.
  static String arDays(int n) => switch (n) {
    1 => 'يوم واحد',
    2 => 'يومان',
    >= 3 && <= 10 => '$n أيام',
    _ => '$n يومًا',
  };

  // ---------------------------------------------------------------- Tabs
  String get tabHome => _t('الرئيسية', 'Accueil', 'Home');
  String get tabStudy => _t('الدراسة', 'Étudier', 'Study');
  // مقاطع = "clips" (the Reels tab).
  String get tabReels => _t('مقاطع', 'Reels', 'Reels');
  // حسابي = "my account".
  String get tabMe => _t('حسابي', 'Moi', 'Me');
  String get liveNow => _t('مباشر الآن', 'En direct', 'Live now');
  // مباشر = "live" (small badge)
  String get liveBadge => _t('مباشر', 'DIRECT', 'LIVE');
  String liveIn(int min) =>
      _t('مباشر بعد $min دقيقة', 'Direct dans $min min', 'Live in $min min');
  // سهرة المنافسة = "competition evening" (Night Battle).
  String get nightBattle => _t('سهرة المنافسة', 'Night Battle', 'Night Battle');

  // -------------------------------------------------------------- Streak
  // "N days in a row"
  String daysInRow(int n) =>
      _t('${arDays(n)} متتالية', '$n jours de suite', '$n days in a row');
  // "Today: 3/5 answers"
  String todayProgress(int done, int goal) => _t(
    'اليوم: $done/$goal إجابات',
    "Aujourd'hui : $done/$goal réponses",
    'Today: $done/$goal answers',
  );
  // يومك محسوب = "your day counts"
  String get todayDone =>
      _t('يومك محسوب ✅', "Aujourd'hui compte ✅", 'Today counts ✅');
  // التجميد = "freezes" (streak protection)
  String get freezes => _t('التجميد', 'Gels', 'Freezes');
  String freezesCount(int n, int max) => '$n/$max';
  String get freezeUsed => _t(
    'استُعمل تجميد: سلسلتك محفوظة',
    'Gel utilisé : ta série est sauve',
    'Freeze used: your streak is safe',
  );
  String get paused => _t(
    'السلسلة متوقفة أيام البكالوريا',
    'Série en pause pendant le bac',
    'Streak paused on bac days',
  );
  // "Next goal: N days"
  String nextMilestone(int n) => _t(
    'الهدف القادم: ${arDays(n)}',
    'Prochain palier : $n jours',
    'Next: $n days',
  );
  // "10 answers in a day, a whole unit, or a challenge = one freeze"
  String get howToEarn => _t(
    '10 إجابات في يوم، أو وحدة كاملة، أو تحدٍّ = تجميد',
    '10 réponses en un jour, un chapitre ou un défi = un gel',
    '10 answers in a day, a chapter or a challenge = a freeze',
  );
  String get streakSheetTitle => _t('سلسلتك', 'Ta série', 'Your streak');
  String celebrateTitle(int n) => _t(
    '${arDays(n)} متتالية 🔥',
    '$n jours de suite 🔥',
    '$n days in a row 🔥',
  );
  // "You studied every day. This is how understanding is built."
  String get celebrateLine => _t(
    'درست كل يوم. هكذا يُبنى الفهم.',
    "Tu as étudié chaque jour. C'est comme ça qu'on comprend.",
    'You studied every day. That is how understanding builds.',
  );
  String get share => _t('شارك', 'Partager', 'Share');
  // واصل = "continue"
  String get continueLabel => _t('واصل', 'Continuer', 'Continue');

  // ---------------------------------------------------------------- Home
  // اختياراتي = "my choices" (the plan's «ديالي» is not used: see glossary)
  String get homeMine => _t('اختياراتي', 'Mes choix', 'Mine');
  String get homeLive => _t('مباشر الليلة', 'Live ce soir', 'Live tonight');
  String get homeSchedule =>
      _t('جدول اليوم', 'Programme du jour', "Today's plan");
  String get homeGroups =>
      _t('اختر مجموعتك', 'Choisis ton groupe', 'Pick your group');
  String get homeChallenges =>
      _t('تحديات تنتظرك', 'Défis qui t’attendent', 'Challenges waiting');
  // مبارزات مفتوحة = "open duels" («اختبار» is avoided: in Algeria it means
  // a term exam)
  String get homeOpenQuiz =>
      _t('مبارزات مفتوحة', 'Duels ouverts', 'Open duels');
  String get homeDream => _t('حلمك', 'Ton rêve', 'Your dream');
  // بكالوريا تجريبية = "mock bac" (bac blanc)
  String get homeMocks => _t('بكالوريا تجريبية', 'Bac blanc', 'Mock bac');
  String get homeQotd =>
      _t('سؤال اليوم', 'Question du jour', 'Question of the day');
  String get myChannels => _t('قنواتي', 'Mes chaînes', 'My channels');
  // قنوات مقترحة لك = "channels suggested for you"
  String get channelsForYou =>
      _t('قنوات مقترحة لك', 'Chaînes pour toi', 'Channels for you');
  String get allChannels =>
      _t('كل القنوات', 'Toutes les chaînes', 'All channels');
  // "Studying now: N"
  String studyingNow(int n) =>
      _t('يدرسون الآن: $n', '$n étudient maintenant', '$n studying now');
  // "Signed up: N"
  String registered(int n) =>
      _t('المسجَّلون: $n', '$n inscrits', '$n signed up');
  // "Free places: N"
  String seatsFree(int n) =>
      _t('أماكن شاغرة: $n', '$n places libres', '$n seats free');
  String get remindMe => _t('ذكّرني', 'Me rappeler', 'Remind me');
  String get join => _t('انضمّ', 'Rejoindre', 'Join');
  String get joined => _t('منضمّ', 'Membre', 'Joined');
  String get joinNow => _t('ادخل الآن', 'Entrer', 'Join now');
  String get play => _t('العب', 'Jouer', 'Play');
  String get start => _t('ابدأ', 'Commencer', 'Start');
  String get pick => _t('اختر', 'Choisir', 'Pick');
  // أنا معكم = "I'm with you" (I'm in)
  String get imIn => _t('أنا معكم', 'Je participe', "I'm in");
  // "Continue from where you stopped"
  String get continueChapter =>
      _t('واصل من حيث توقفت', 'Reprendre', 'Continue where you stopped');
  // "No connection · Home from 14:20"
  String offlineHomeFrom(String time) => _t(
    'دون اتصال · الرئيسية من $time',
    'Hors ligne · Accueil de $time',
    'Offline · Home from $time',
  );
  String get couldntRefresh =>
      _t('تعذّر التحديث', 'Actualisation impossible', "Couldn't refresh");
  String get retry => _t('أعد المحاولة', 'Réessayer', 'Retry');
  String get needsInternet =>
      _t('يتطلب الإنترنت', 'Internet nécessaire', 'Needs internet');
  // "Days left to the bac"
  String get bacDaysLeftLabel =>
      _t('يومًا على البكالوريا', 'jours avant le bac', 'days to the bac');
  // دفعة بكالوريا 2027 = "bac class of 2027"
  String get bacClass =>
      _t('دفعة بكالوريا 2027', 'Promo bac 2027', 'Class of bac 2027');
  // روبوت فهمت = "Fhemt robot" (the bot label)
  String get botLabel => _t('روبوت فهمت', 'Bot Fhemt', 'Fhemt bot');
  // إعادة = "replay"
  String get replayLabel => _t('إعادة', 'Rediffusion', 'Replay');
  String get levelMedium => _t('متوسط', 'moyen', 'medium');
  String days(int n) => _t(arDays(n), '$n jours', '$n days');

  // ------------------------------------------------------------ Channels
  String get official =>
      _t('فهمت · رسمي', 'Fhemt · officiel', 'Fhemt · official');
  String get leave => _t('مغادرة القناة', 'Quitter la chaîne', 'Leave channel');
  String get leftChannel => _t(
    'غادرت القناة. يمكنك العودة متى شئت.',
    'Tu as quitté la chaîne. Reviens quand tu veux.',
    'Left the channel. Join again anytime.',
  );
  // "A notification for the 20:00 session?"
  String get notifySession => _t(
    'تنبيه لحصة الساعة 20:00؟',
    'Te prévenir pour la séance de 20:00 ?',
    'Notify me for the 20:00 session?',
  );
  String get lessonOfDay =>
      _t('درس اليوم', 'Leçon du jour', 'Lesson of the day');
  // ادرسه = "study it"
  String get studyIt => _t('ادرسه', 'Étudier', 'Study it');
  // "Answers: N"
  String answersCount(int n) =>
      _t('عدد الإجابات: $n', '$n réponses', '$n answers');
  // "Class results after 5 answers" (القسم = the class)
  String get resultsAfter5 => _t(
    'نتائج القسم بعد 5 إجابات',
    'Résultats de la classe après 5 réponses',
    'Class results after 5 answers',
  );
  String get answerToSee => _t(
    'أجب لترى نتائج القسم',
    'Réponds pour voir la classe',
    'Answer to see the class',
  );
  String bacYear(int y) => _t('بكالوريا $y', 'Bac $y', 'Bac $y');
  String get mistakeOfDay =>
      _t('خطأ اليوم', 'Erreur du jour', 'Mistake of the day');
  String get findMistake => _t(
    'أين الخطأ؟ اضغط على السطر',
    "Où est l'erreur ? Touche la ligne",
    'Where is the mistake? Tap the line',
  );
  // الحصة تبدأ = "the session starts"
  String get sessionStarts =>
      _t('الحصة تبدأ', 'La séance commence', 'Session starts');
  // "The session at 20:00" (على الساعة = at, Algerian written style)
  String sessionAt(String time) =>
      _t('الحصة على الساعة $time', 'Séance à $time', 'Session at $time');
  String get sessionLive =>
      _t('الحصة بدأت', 'La séance a commencé', 'Session is on');
  // "Total study in the room tonight: N h"
  String roomStudied(int hours) => _t(
    'مجموع الدراسة في الغرفة الليلة: $hours سا',
    'La salle a étudié $hours h ce soir',
    'The room studied $hours h tonight',
  );
  // "25 minutes of study + 5 rest"
  String get rhythm => _t(
    '25 دقيقة دراسة + 5 راحة',
    '25 min + 5 min pause',
    '25 min + 5 min break',
  );
  String get notifyMe => _t('نبّهني', 'Me prévenir', 'Notify me');
  String get answerReveal => _t('الإجابة', 'La réponse', 'The answer');
  String get save => _t('احفظ', 'Enregistrer', 'Save');
  String get saved => _t('محفوظ', 'Enregistré', 'Saved');
  String get simpleExplanation =>
      _t('شرح مبسّط', 'Explication simple', 'Simple explanation');
  // فهمتها؟ = "did you get it?" (correct Fusha too; Algerian use not
  // confirmed online: native check)
  String get fhemtha => _t('فهمتها؟', 'Compris ?', 'Got it?');
  // فهمت = "I understood"
  String get gotIt => _t('فهمت ✅', "J'ai compris ✅", 'Got it ✅');
  // لم أفهم بعد = "I haven't understood yet"
  String get stillLost =>
      _t('لم أفهم بعد 🤔', 'Toujours perdu 🤔', 'Still lost 🤔');
  String get evenSimpler =>
      _t('أبسط من هذا', 'Encore plus simple', 'Even simpler');
  String get watchVideo =>
      _t('شاهد الفيديو', 'Voir la vidéo', 'Watch the video');
  // الدرس كاملًا = "the whole lesson"
  String get fullLesson => _t('الدرس كاملًا', 'Leçon complète', 'Full lesson');
  // يوجد خطأ هنا = "there is a mistake here"
  String get thisIsWrong => _t('يوجد خطأ هنا', "C'est faux", 'This is wrong');
  String get example => _t('مثال', 'Exemple', 'Example');
  // Preset replies (students never type).
  // فهمت = "I understood"
  String get presetGotIt => _t('فهمت', "J'ai compris", 'Got it');
  // أعد الشرح = "explain again" (Fusha: the Darija «عاودلي الشرح» could
  // not be confirmed as Algerian, see ARABIC_GLOSSARY.md)
  String get presetExplainAgain =>
      _t('أعد الشرح', 'Réexplique', 'Explain again');
  // [DARIJA] صعيبة! = "it's hard!"
  String get presetHard => _t('صعيبة!', 'Difficile !', 'Hard one!');
  String get replies => _t('ردود', 'Réponses', 'Replies');
  String get firstPostAt => _t(
    'أول منشور على الساعة 08:00',
    'Premier post à 08:00',
    'First post at 08:00',
  );
  String get beingChecked =>
      _t('قيد المراجعة', 'En vérification', 'Being checked');
  String get today => _t('اليوم', "Aujourd'hui", 'Today');
  String get yesterday => _t('أمس', 'Hier', 'Yesterday');
  // انضم لقنوات شعبتك = "join your stream's channels" (شعبة = stream)
  String get joinTitle => _t(
    'انضم لقنوات شعبتك',
    'Rejoins les chaînes de ta filière',
    "Join your stream's channels",
  );
  // "A question every day and a revision session at 20:00"
  String get joinWhy => _t(
    'سؤال كل يوم وحصة مراجعة على الساعة 20:00',
    'Une question par jour et une séance à 20:00',
    'A question a day and a study session at 20:00',
  );
  String get joinAll => _t('انضم إلى الكل', 'Tout rejoindre', 'Join all');
  // تخطَّ = "skip"
  String get skip => _t('تخطَّ', 'Passer', 'Skip');
  // متابعة = "continue"
  String continueN(int n) =>
      _t('متابعة ($n)', 'Continuer ($n)', 'Continue ($n)');
  String get joinLater => _t(
    'يمكنك الانضمام لاحقًا من الرئيسية',
    "Tu pourras rejoindre plus tard depuis l'accueil",
    'You can join later from Home',
  );
  // "We will join when the connection comes back"
  String get willJoinOnline => _t(
    'سننضم عند عودة الاتصال',
    'On rejoint dès le retour d’internet',
    'Will join when online',
  );
  // "No connection · last 7 days"
  String get offlineCached => _t(
    'دون اتصال · آخر 7 أيام',
    'Hors ligne · 7 derniers jours',
    'Offline · last 7 days',
  );
  // "Start with one question, the rest will come"
  String get emptyHome => _t(
    'ابدأ بسؤال واحد، والباقي سيأتي',
    'Commence par une question, le reste suit',
    'Start with one question, the rest follows',
  );
  String get emptyChannels => _t(
    'لم تنضم إلى أي قناة بعد',
    "Tu n'as rejoint aucune chaîne",
    'No channels joined yet',
  );
}
