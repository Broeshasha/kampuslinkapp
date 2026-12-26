import 'package:flutter/widgets.dart';

import 'tokens.dart' show FSubject;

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
  // العب = "play" (the Play tab: games, Night Battle, league).
  String get tabPlay => _t('العب', 'Jouer', 'Play');
  // مقاطع = "clips" (the Reels tab; Nav V2 16 Dec: a bottom tab again).
  // NEEDS NATIVE CHECK: ar مقاطع / fr Reels as a tab name.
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
  String daysInRow(int n) => _t(
    '${arDays(n)} متتالية',
    n == 1 ? '1 jour de suite' : '$n jours de suite',
    n == 1 ? '1 day in a row' : '$n days in a row',
  );
  // The same label WITHOUT the number, for cards that already show the
  // number big next to it ("6" + "days in a row").
  // أيام متتالية = "days in a row"; يومًا متتاليًا = same, 11+ form.
  String daysInRowLabel(int n) => _t(
    switch (n) {
      1 => 'يوم',
      2 => 'يومان',
      >= 3 && <= 10 => 'أيام متتالية',
      _ => 'يومًا متتاليًا',
    },
    n == 1 ? 'jour de suite' : 'jours de suite',
    n == 1 ? 'day in a row' : 'days in a row',
  );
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
  // اختياراتي = "my choices" (founder decision 1 Dec; «ديالي» not used)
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
  // NEEDS NATIVE CHECK. رسائل جديدة = "new messages" (the line above the
  // first unread post of a channel, like WhatsApp)
  String get newPosts =>
      _t('رسائل جديدة', 'Nouveaux messages', 'New messages');
  // NEEDS NATIVE CHECK. "N new messages, go to the newest" (screen reader
  // label of the round ↓ button; N = 0: "go to the newest")
  String toNewest(int n) => n > 0
      ? _t('رسائل جديدة: $n، انزل إلى الأحدث', '$n nouveaux messages, aller au plus récent',
          '$n new messages, go to the newest')
      : _t('انزل إلى الأحدث', 'Aller au plus récent', 'Go to the newest');
  // NEEDS NATIVE CHECK. "N unread" (a channel's badge, screen reader)
  String unreadN(int n) =>
      _t('غير مقروءة: $n', '$n non lus', '$n unread');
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
  // "Students' answers are shown after 5 answers" (the % come from all
  // Fhemt students, not the real class: founder decision 1 Dec)
  String get resultsAfter5 => _t(
    'تظهر إجابات التلاميذ بعد 5 إجابات',
    'Réponses des élèves après 5 réponses',
    "Students' answers after 5 answers",
  );
  // "Answer to see the students' answers"
  String get answerToSee => _t(
    'أجب لترى إجابات التلاميذ',
    'Réponds pour voir les réponses des élèves',
    "Answer to see students' answers",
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
  // NEEDS NATIVE CHECK. "From the Fhemt team" (official / countdown posts)
  String get fromFhemtTeam =>
      _t('من فريق فهمت', "De l'équipe Fhemt", 'From the Fhemt team');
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
    // "A question a day and a card every evening" (what the channels really post)
    'سؤال كل يوم وبطاقة كل مساء',
    'Une question par jour et une carte chaque soir',
    'A question a day and a card every evening',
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

  // ----------------------------------------------------------- Study tab
  // موادي = "my subjects"
  String get mySubjects => _t('موادي', 'Mes matières', 'My subjects');
  // الوحدة = "the unit" (a textbook chapter in Algerian 3AS books)
  String unitN(int n) => _t('الوحدة $n', 'Chapitre $n', 'Chapter $n');
  // "N/M lessons"
  String lessonsDone(int done, int total) =>
      _t('الدروس: $done/$total', '$done/$total leçons', '$done/$total lessons');
  // "Lesson N"
  String lessonN(int n) => _t('الدرس $n', 'Leçon $n', 'Lesson $n');
  // "N min"
  String minutes(int n) => _t('$n د', '$n min', '$n min');
  // متقنة = "mastered" (80%+ on the unit's questions)
  String get mastered => _t('متقنة', 'Maîtrisé', 'Mastered');
  // "Mastered units: N/M"
  String unitsMastered(int done, int total) => _t(
    'وحدات متقنة: $done/$total',
    'Chapitres maîtrisés : $done/$total',
    'Chapters mastered: $done/$total',
  );
  // تمارين = "exercises" (practice)
  String get practice => _t('تمارين', 'Exercices', 'Practice');
  // مواضيع البكالوريا = "bac exam papers"
  String get bacPapers =>
      _t('مواضيع البكالوريا', 'Sujets du bac', 'Bac papers');
  // "Download the unit (1.2 MB)"
  String downloadUnit(String size) => _t(
    'تحميل الوحدة ($size)',
    'Télécharger ($size)',
    'Download chapter ($size)',
  );
  // محمّلة = "downloaded"
  String get downloaded => _t('محمّلة', 'Téléchargé', 'Downloaded');
  // "Downloading… 40%"
  String downloading(int pct) =>
      _t('جارٍ التحميل $pct%', 'Téléchargement $pct %', 'Downloading $pct%');
  // "Download failed"
  String get downloadFailed =>
      _t('تعذّر التحميل', 'Échec du téléchargement', 'Download failed');
  // "You are on mobile internet" (Algerian operators: «إنترنت»,
  // «الهاتف النقال»; never «بيانات الجوال»)
  String get onMobileData => _t(
    'أنت على إنترنت الهاتف النقال',
    'Tu es en données mobiles',
    'You are on mobile data',
  );
  // "Downloaded lessons work without internet"
  String get worksOffline => _t(
    'الدروس المحمّلة تعمل دون إنترنت',
    'Les leçons téléchargées marchent sans internet',
    'Downloaded lessons work offline',
  );
  // "No connection · downloaded lessons only"
  String get offlineStudy => _t(
    'دون اتصال · الدروس المحمّلة فقط',
    'Hors ligne · leçons téléchargées seulement',
    'Offline · downloaded lessons only',
  );
  // "No subjects yet"
  String get emptySubjects =>
      _t('لا توجد مواد بعد', 'Pas encore de matières', 'No subjects yet');
  // "Your readiness"
  String get readiness => _t('جاهزيتك', 'Ta préparation', 'Your readiness');
  // سؤال سريع = "quick question" (check question inside the lesson)
  String get quickQuestion =>
      _t('سؤال سريع', 'Question rapide', 'Quick question');
  // "Correct answer"
  String get correct => _t('إجابة صحيحة', 'Bonne réponse', 'Correct');
  // "The right answer: …"
  String get rightAnswerIs =>
      _t('الإجابة الصحيحة:', 'La bonne réponse :', 'The right answer:');
  // "Tap to zoom"
  String get tapToZoom =>
      _t('اضغط للتكبير', 'Touche pour zoomer', 'Tap to zoom');
  // "Continue the lesson"
  String get continueLesson =>
      _t('واصل الدرس', 'Continuer la leçon', 'Continue the lesson');

  // ----------------------------------------------------- Home spotlight
  // "Live at 20:00"
  String spotLiveAt(String time) =>
      _t('مباشر على الساعة $time', 'En direct à $time', 'Live at $time');
  // "Starts in 12:04" (live countdown)
  String startsIn(String mmss) =>
      _t('يبدأ بعد $mmss', 'Commence dans $mmss', 'Starts in $mmss');
  // "New challenge"
  String get spotChallenge => _t('تحدٍّ جديد', 'Nouveau défi', 'New challenge');
  // "New in the app"
  String get spotNew => _t('جديد', 'Nouveau', 'New');
  // "Revision room open"
  String get spotRoom => _t(
    'غرفة المراجعة مفتوحة',
    'Salle de révision ouverte',
    'Revision room open',
  );
  // "A friend challenged you"
  String get spotFriendChallenge =>
      _t('صديق تحدّاك', 'Un ami t’a défié', 'A friend challenged you');
  // "Welcome back"
  String get spotWelcomeBack =>
      _t('مرحبًا بعودتك', 'Content de te revoir', 'Welcome back');
  // "A 5-minute review to restart"
  String get spotWelcomeBackLine => _t(
    'مراجعة 5 دقائق للانطلاق من جديد',
    'Une révision de 5 minutes pour repartir',
    'A 5-minute review to restart',
  );
  // "New video series"
  String get spotVideoSeries =>
      _t('سلسلة فيديو جديدة', 'Nouvelle série vidéo', 'New video series');
  // "Start your first match"
  String get spotFirstMatch => _t(
    'ابدأ مباراتك الأولى',
    'Lance ton premier match',
    'Start your first match',
  );
  // "5 questions in your stream"
  String get spotFirstMatchLine => _t(
    '5 أسئلة في شعبتك',
    '5 questions de ta filière',
    '5 questions in your stream',
  );
  // "Open" / "Watch"
  String get open => _t('افتح', 'Ouvrir', 'Open');
  String get watch => _t('شاهد', 'Regarder', 'Watch');
  // "Revise" (calendar slide)
  String get revise => _t('راجع', 'Réviser', 'Revise');
  // "Slide N of M"
  String slideOf(int n, int m) =>
      _t('الشريحة $n من $m', 'Diapo $n sur $m', 'Slide $n of $m');

  // ---------------------------------------------------------- Mock exams
  // "Question by question"
  String get modeOneByOne =>
      _t('سؤالًا بسؤال', 'Question par question', 'Question by question');
  // الموضوع كاملًا = "the whole paper"
  String get modeFullPaper =>
      _t('الموضوع كاملًا', 'Sujet complet', 'Full paper');
  // "Timed by points: saved time carries over"
  String get modeOneByOneHint => _t(
    'وقت لكل سؤال حسب نقاطه، والوقت الموفَّر يُضاف للتالي',
    'Temps par question selon les points ; le temps gagné est reporté',
    'Timed by points; saved time carries over',
  );
  // "Like the real exam day"
  String get modeFullPaperHint =>
      _t('مثل يوم الامتحان', "Comme le jour de l'examen", 'Like exam day');
  // المدة = "duration"
  String duration(String d) => _t('المدة: $d', 'Durée : $d', 'Duration: $d');
  // "Subject 1" / "Subject 2" (the candidate chooses one of two)
  String subjectN(int n) => n == 1
      ? _t('الموضوع الأول', 'Sujet 1', 'Subject 1')
      : _t('الموضوع الثاني', 'Sujet 2', 'Subject 2');
  // التمرين = "the exercise"
  String exerciseN(int n) => _t('التمرين $n', 'Exercice $n', 'Exercise $n');
  // "N points" (official bac papers write «04 نقاط»)
  String points(num n) => _t(arPoints(n), '$n pts', '$n pts');

  /// Arabic "N points": 1 نقطة واحدة, 2 نقطتان, 3-10 نقاط, 11+ نقطة;
  /// halves stay as digits + نقطة.
  static String arPoints(num n) {
    if (n is! int && n != n.roundToDouble()) return '$n نقطة';
    final i = n.round();
    final two = i.toString().padLeft(2, '0');
    return switch (i) {
      1 => 'نقطة واحدة',
      2 => 'نقطتان',
      >= 3 && <= 10 => '$two نقاط',
      _ => '$i نقطة',
    };
  }

  // "Time left"
  String get timeLeft => _t('الوقت المتبقي', 'Temps restant', 'Time left');
  // أجب على ورقة الإجابة = "answer on the answer sheet" (drawing / long
  // answers). Official papers say «ورقة الإجابة»; the plan's «أجب على
  // الورقة» was not found on Algerian papers.
  String get answerOnPaper =>
      _t('أجب على ورقة الإجابة', 'Réponds sur ta feuille', 'Answer on paper');
  // تحقق بنفسك = "check yourself"
  String get selfCheck =>
      _t('تحقق بنفسك', 'Vérifie toi-même', 'Check yourself');
  String get next => _t('التالي', 'Suivant', 'Next');
  // "Finish"
  String get finish => _t('إنهاء', 'Terminer', 'Finish');
  // "Summary"
  String get summary => _t('الملخص', 'Résumé', 'Summary');
  // "Answered: N/M"
  String answered(int a, int b) =>
      _t('أجبت: $a/$b', 'Répondu : $a/$b', 'Answered: $a/$b');
  // "Time used"
  String timeUsed(String t) =>
      _t('الوقت المستعمل: $t', 'Temps utilisé : $t', 'Time used: $t');
  // التصحيح = "the correction"
  String get seeCorrection =>
      _t('شاهد التصحيح', 'Voir la correction', 'See the correction');
  // "Self-checked on paper: N/M"
  String paperChecked(int a, int b) => _t(
    'تحققت على الورقة: $a/$b',
    'Vérifié sur papier : $a/$b',
    'Checked on paper: $a/$b',
  );
  // ------------------------------------------------- Core loop (Daily 5)
  // تحدي اليوم = "today's challenge" (the Daily 5; founder's name)
  String get daily5 => _t('تحدي اليوم', 'Défi du jour', "Today's challenge");
  // "5 bac-level questions" (founder, 1 Dec: honest title; the questions
  // come from our reviewed pools, not always from a real bac paper)
  String get daily5Line => _t(
    '5 أسئلة بمستوى البكالوريا',
    '5 questions niveau bac',
    '5 bac-level questions',
  );
  // "N/5 done"
  // "Today's challenge needs the internet once (then it works offline)."
  String get daily5Offline => _t(
    'تحدي اليوم يحتاج الإنترنت مرة واحدة، ثم يعمل دون اتصال.',
    "Le défi du jour a besoin d'internet une fois, puis il marche hors ligne.",
    "Today's challenge needs the internet once, then it works offline.",
  );
  // TODO(native-check): "No questions for your stream today."
  String get daily5NoneToday => _t(
    'لا توجد أسئلة لشعبتك اليوم.',
    "Pas de questions pour ta filière aujourd'hui.",
    'No questions for your stream today.',
  );
  String daily5Progress(int n) => _t('أنجزت $n/5', '$n/5 faites', '$n/5 done');
  // "Done for today ✅ New questions tomorrow"
  String get daily5Done => _t(
    'أنجزته اليوم ✅ أسئلة جديدة غدًا',
    "Fait aujourd'hui ✅ Nouvelles questions demain",
    'Done today ✅ New questions tomorrow',
  );
  // "Works without internet"
  String get worksWithoutNet =>
      _t('يعمل دون إنترنت', 'Marche sans internet', 'Works offline');
  // أنا أحضّر... = "I am preparing..." (onboarding, from the plan)
  String get iPrepare =>
      _t('أنا أحضّر...', 'Je prépare...', "I'm preparing...");
  // TODO(native-check): "Change my stream" (Me > my studies)
  String get changeStream => _t('غيّر شعبتك', 'Changer de filière', 'Change my stream');
  // TODO(native-check): "Your subjects and lessons change. Your progress is kept."
  String get changeStreamLine => _t(
    'ستتغيّر موادك ودروسك. يبقى تقدّمك محفوظًا.',
    'Tes matières et tes leçons changent. Ta progression est gardée.',
    'Your subjects and lessons change. Your progress is kept.',
  );
  // University = FROZEN (founder, Dec 2026): the calm note a 1.4.0
  // university student sees (Study tab, Me > Settings > My studies).
  // أصبح فهمت يركّز على البكالوريا = "Fhemt now focuses on the bac".
  String get universityFrozenNote => _t(
    'أصبح فهمت يركّز على البكالوريا. يبقى محتواك الجامعي متاحًا هنا.',
    'Fhemt se concentre désormais sur le bac. Ton contenu universitaire reste disponible ici.',
    'Fhemt is now focused on the bac. Your university content stays available here.',
  );
  // "Not open yet" (sheet title)
  String get otherStreamsTitle =>
      _t('لم تُفتح بعد', 'Pas encore ouvertes', 'Not open yet');
  // "Your bac papers are different. We will open your stream when its first subject is ready."
  String get otherStreamsLine => _t(
    'مواضيع البكالوريا في شعبتك مختلفة. سنفتح شعبتك عندما تجهز أول مادة.',
    "Tes épreuves du bac sont différentes. On ouvre ta filière quand sa première matière est prête.",
    'Your bac papers are different. We will open your stream when its first subject is ready.',
  );
  // "We'll let you know" (after Notify me)
  String get notifyMeDone =>
      _t('سنُعلمك', 'On te prévient', "We'll let you know");
  // "Choose a username"
  String get pickUsername =>
      _t('اختر اسم مستخدم', "Choisis un nom d'utilisateur", 'Pick a username');
  // "Don't use your full real name" (from the plan)
  String get usernameHint => _t(
    'لا تستعمل اسمك الحقيقي الكامل',
    "N'utilise pas ton vrai nom complet",
    "Don't use your full real name",
  );
  // "Another one" (reroll)
  String get anotherOne => _t('اسم آخر', 'Un autre', 'Another one');
  // "This name is taken"
  String get usernameTaken =>
      _t('هذا الاسم مستعمل', 'Ce nom est déjà pris', 'This name is taken');
  // "This name is not allowed"
  String get usernameNotAllowed => _t(
    'هذا الاسم غير مسموح به',
    "Ce nom n'est pas autorisé",
    'This name is not allowed',
  );
  // "3 to 20 characters: a-z, 0-9, _ or ."
  String get usernameFormat => _t(
    'من 3 إلى 20 حرفًا: a-z أو 0-9 أو _ أو .',
    'De 3 à 20 caractères : a-z, 0-9, _ ou .',
    '3 to 20 characters: a-z, 0-9, _ or .',
  );
  // "Soon" (a stream that is not open yet)
  String get soon => _t('قريبًا', 'Bientôt', 'Soon');
  // "Something went wrong. Try again."
  String get tryAgainError => _t(
    'حدث خطأ. حاول مرة أخرى.',
    'Un problème est survenu. Réessaie.',
    'Something went wrong. Try again.',
  );
  // "Your first match"
  String get firstMatch =>
      _t('مباراتك الأولى', 'Ton premier match', 'Your first match');
  // "Fhemt bot · beginner"
  String get botBeginner => _t('مبتدئ', 'débutant', 'beginner');
  // "You"
  String get you => _t('أنت', 'Toi', 'You');
  // "N correct answers in a row ⚡"
  String combo(int n) => _t(
    '$n إجابات صحيحة متتالية ⚡',
    '$n bonnes réponses de suite ⚡',
    '$n in a row ⚡',
  );
  // "Correct!"
  String get rightBang => _t('صحيح!', 'Juste !', 'Correct!');
  // "Not this one"
  String get notThisOne => _t('ليست هذه', 'Pas celle-ci', 'Not this one');
  // "Time is up"
  String get timeUp => _t('انتهى الوقت', 'Temps écoulé', "Time's up");
  // الحل = "the solution"
  String get solution => _t('الحل', 'La solution', 'Solution');
  // "Review this lesson"
  String get reviewLesson =>
      _t('راجع هذا الدرس', 'Revoir cette leçon', 'Review this lesson');
  // "+1 day for your streak"
  String get streakTick =>
      _t('+1 يوم لسلسلتك', '+1 jour pour ta série', '+1 day for your streak');
  // "You won!"
  String get youWon => _t('فزت!', 'Tu as gagné !', 'You won!');
  // "So close! Play again?"
  String get soClose => _t(
    'اقتربت كثيرًا! العب مرة أخرى؟',
    'Si près ! On rejoue ?',
    'So close! Play again?',
  );
  // "Play again"
  String get playAgain => _t('العب مرة أخرى', 'Rejouer', 'Play again');
  // "Score: 4 - 3"
  String scoreLine(int a, int b) =>
      _t('النتيجة: $a - $b', 'Score : $a - $b', 'Score: $a - $b');
  // "N/5 correct"
  String outOf5(int n) => _t('$n/5 صحيحة', '$n/5 justes', '$n/5 correct');
  // "N days left to 7 🔥" (next milestone)
  String daysToMilestone(int left, int m) => _t(
    'بقي ${arDays(left)} لتبلغ $m 🔥',
    'Encore $left j pour atteindre $m 🔥',
    '$left more to reach $m 🔥',
  );
  // "Surprise! A bonus freeze ❄️"
  String get surpriseFreeze => _t(
    'مفاجأة! تجميد إضافي ❄️',
    'Surprise ! Un gel bonus ❄️',
    'Surprise! A bonus freeze ❄️',
  );
  // "Your streak is safe ❄️"
  String get streakSafe =>
      _t('سلسلتك محفوظة ❄️', 'Ta série est sauve ❄️', 'Your streak is safe ❄️');
  // "Back to Home"
  String get backHome =>
      _t('العودة إلى الرئيسية', "Retour à l'accueil", 'Back to Home');
  // "Remind you tomorrow?"
  String get remindTomorrow =>
      _t('نذكّرك غدًا؟', 'On te le rappelle demain ?', 'Remind you tomorrow?');
  // Home «تحدي اليوم» card: "Reminder: 18:30" / "Set a reminder time"
  String reminderAt(String hhmm) =>
      _t('التذكير: $hhmm', 'Rappel : $hhmm', 'Reminder: $hhmm');
  String get setReminderTime =>
      _t('اختر وقت التذكير', 'Choisir l’heure du rappel', 'Set a reminder time');
  // "When do you usually study?"
  String get whenStudy => _t(
    'متى تدرس عادةً؟',
    "Quand étudies-tu d'habitude ?",
    'When do you usually study?',
  );
  // "After school" / "After dinner" / "Late evening" (never after 22:00)
  String get slotAfterSchool =>
      _t('بعد المدرسة', "Après l'école", 'After school');
  String get slotAfterDinner =>
      _t('بعد العشاء', 'Après le dîner', 'After dinner');
  String get slotLate =>
      _t('في آخر السهرة', 'En fin de soirée', 'Late evening');
  // "Your phone will ask to allow notifications"
  String get permissionNext => _t(
    'سيطلب هاتفك السماح بالإشعارات',
    'Ton téléphone va demander d’autoriser les notifications',
    'Your phone will ask to allow notifications',
  );
  // "Not now"
  String get notNow => _t('ليس الآن', 'Pas maintenant', 'Not now');

  // ------------------------------------------------- Push texts (preview)
  // "Your 5 bac-level questions are ready 🔥"
  String get pushDaily => _t(
    'أسئلتك الخمسة بمستوى البكالوريا جاهزة 🔥',
    'Tes 5 questions niveau bac sont prêtes 🔥',
    'Your 5 bac-level questions are ready 🔥',
  );
  // "You asked us to remind you: today's challenge is waiting"
  String get pushDailyLine => _t(
    'طلبت أن نذكّرك: تحدي اليوم في انتظارك',
    "Tu as demandé un rappel : le défi du jour t'attend",
    "You asked for a reminder: today's challenge is waiting",
  );
  // "N of 10 students got this question wrong. Do you know the answer?"
  String pushComebackPct(int n) => _t(
    '$n من 10 تلاميذ أخطأوا في هذا السؤال. هل تعرف الإجابة؟',
    '$n élèves sur 10 se sont trompés. Tu connais la réponse ?',
    '$n of 10 students got this wrong. Do you know the answer?',
  );
  // "A bac question for you. 30 seconds?"
  String get pushComebackPlain => _t(
    'سؤال من البكالوريا ينتظرك. 30 ثانية؟',
    'Une question du bac pour toi. 30 secondes ?',
    'A bac question for you. 30 seconds?',
  );

  // "Game sounds" / "Silent when your phone is on silent"
  String get gameSounds => _t('أصوات اللعب', 'Sons du jeu', 'Game sounds');
  String get gameSoundsHint => _t(
    'صامتة عندما يكون هاتفك على الوضع الصامت',
    'Muets quand ton téléphone est en silencieux',
    'Silent when your phone is on silent',
  );
  // الاهتزاز = "vibration" (Settings switch: every haptic of the app)
  String get vibration => _t('الاهتزاز', 'Vibrations', 'Vibration');
  // "A light buzz on taps and in games"
  String get vibrationHint => _t(
    'اهتزاز خفيف عند اللمس وفي الألعاب',
    'Petite vibration au toucher et dans les jeux',
    'A light buzz on taps and in games',
  );

  // ------------------------------------------- Empty / error states (E)
  // "You're offline"
  String get offlineTitle =>
      _t('أنت دون اتصال', 'Tu es hors ligne', "You're offline");
  // "Check your connection, then try again"
  String get checkConnection => _t(
    'تحقّق من الاتصال ثم أعد المحاولة',
    'Vérifie ta connexion, puis réessaie',
    'Check your connection, then try again',
  );
  // "Refreshing" (pull-to-refresh, read by TalkBack)
  String get refreshing => _t('جارٍ التحديث', 'Actualisation', 'Refreshing');

  // --------------------------------------------------------------- Reels
  // هل تعلم؟ = "did you know?"
  String get didYouKnow => _t('هل تعلم؟', 'Le savais-tu ?', 'Did you know?');
  // "Tap to flip"
  String get tapToFlip =>
      _t(
    'المس لرؤية الإجابة',
    'Touche pour voir la réponse',
    'Tap to see the answer',
  ); // same words as the episode cards (l10n tapToFlip)
  // "Swipe up for the next one"
  String get swipeUp =>
      _t('اسحب للأعلى للتالي', 'Glisse vers le haut', 'Swipe up for the next');
  // "Flash card" / "Summary"
  String get flashCard => _t('بطاقة مراجعة', 'Carte de révision', 'Flash card');
  String get summaryCard => _t('ملخص', 'Résumé', 'Summary');
  // "On mobile internet · 2.1 MB"
  String onDataSize(String size) => _t(
    'على إنترنت الهاتف · $size',
    'Données mobiles · $size',
    'Mobile data · $size',
  );
  // "Play"
  String get playVideo => _t('شغّل', 'Lire', 'Play');
  // "Saved on your phone"
  String get savedOnPhone => _t(
    'محفوظ على هاتفك',
    'Enregistré sur ton téléphone',
    'Saved on your phone',
  );
  // "Stop and think: what happens next?"
  String get predictNext => _t(
    'توقّف وفكّر: ماذا سيحدث بعد ذلك؟',
    'Stop ! Que va-t-il se passer ?',
    'Stop and think: what happens next?',
  );
  // "Video not working? Read the text instead" («متوقف» could mean
  // paused on purpose, so it is not used)
  String get readInstead => _t(
    'الفيديو لا يعمل؟ اقرأ النص بدلًا منه',
    'La vidéo bloque ? Lis-la plutôt',
    'Video not working? Read it instead',
  );
  // "Key moments"
  String get keyFrames => _t('أهم اللقطات', 'Moments clés', 'Key moments');
  // "Question about the video"
  String get afterVideoQuiz => _t(
    'سؤال حول الفيديو',
    'Question sur la vidéo',
    'Question about the video',
  );
  // "Offline · saved items"
  String get offlineSaved => _t(
    'دون اتصال · العناصر المحفوظة',
    'Hors ligne · éléments enregistrés',
    'Offline · saved items',
  );
  // "Your weak spot"
  String get weakSpot =>
      _t('نقطة تحتاج مراجعة', 'Point à revoir', 'Your weak spot');
  // النص المكتوب = "the written text" (captions; «ترجمة» would mean a
  // translation)
  String get captions => _t('النص المكتوب', 'Sous-titres', 'Captions');

  // ------------------------------------------------------------- Me tab
  // الصورة الرمزية = "the avatar" (illustrated; no photo upload)
  String get avatar => _t('الصورة الرمزية', 'Avatar', 'Avatar');
  String get chooseAvatar =>
      _t('اختر صورتك الرمزية', 'Choisis ton avatar', 'Choose your avatar');
  // احفظ تقدّمك = "save your progress"
  String get saveProgress =>
      _t('احفظ تقدّمك', 'Garde ta progression', 'Save your progress');
  // "Link a Google account to keep your progress on any phone."
  String get saveProgressLine => _t(
    'اربط حساب Google لتحتفظ بتقدّمك على أي هاتف.',
    'Relie un compte Google pour garder ta progression sur tout téléphone.',
    'Link a Google account to keep your progress on any phone.',
  );
  // "Keep your N-day streak on any phone." (calm, no fear)
  String saveStreakLine(int n) => _t(
    'احتفظ بسلسلة ${arDays(n)} على أي هاتف.',
    'Garde ta série de $n jours sur tout téléphone.',
    'Keep your $n-day streak on any phone.',
  );
  String get linkGoogle =>
      _t('ربط حساب Google', 'Relier Google', 'Link Google');
  // ---------------------------------------------------------- unlock as you go (job 7)
  // "New: subject channels"
  String get newChannels => _t(
    'جديد: قنوات المواد',
    'Nouveau : les chaînes',
    'New: subject channels',
  );
  // "New: challenge a friend"
  String get newChallenge => _t(
    'جديد: تحدَّ صديقًا',
    'Nouveau : défie un ami',
    'New: challenge a friend',
  );

  // ---------------------------------------------------------- challenge a friend (job 6)
  // تحدَّ صديقًا = "Challenge a friend"
  String get challengeFriend =>
      _t('تحدَّ صديقًا', 'Défie un ami', 'Challenge a friend');
  // The fixed challenge titles (no free text). Keys = kl-challenge TITLES.
  String challengeTitle(String key) => switch (key) {
    // "Can you beat me?"
    'beat_me' => _t('هل تتفوّق عليّ؟', 'Tu me bats ?', 'Can you beat me?'),
    // "Did you get this chapter?"
    'chapter_check' => _t(
      'هل فهمت هذا الفصل؟',
      'Tu as compris ce chapitre ?',
      'Did you get this chapter?',
    ),
    // "Bac warm-up"
    'bac_warmup' => _t('تسخين للبكالوريا', 'Échauffement bac', 'Bac warm-up'),
    // "Quick round"
    'quick_five' => _t('جولة سريعة', 'Partie rapide', 'Quick round'),
    // "Revision duel"
    'revision_duel' => _t('مبارزة مراجعة', 'Duel de révision', 'Revision duel'),
    _ => _t('تحدٍّ', 'Défi', 'Challenge'),
  };
  String get pickChapter =>
      _t('اختر الفصل', 'Choisis le chapitre', 'Pick the chapter');
  // "N questions" (Arabic noun form by number: 3-10 أسئلة, 11+ سؤالًا)
  String questionsCount(int n) =>
      _t(arQuestions(n), '$n questions', '$n questions');

  /// Arabic "N questions": 1 سؤال واحد, 2 سؤالان, 3-10 أسئلة, 11+ سؤالًا.
  static String arQuestions(int n) => switch (n) {
    1 => 'سؤال واحد',
    2 => 'سؤالان',
    >= 3 && <= 10 => '$n أسئلة',
    _ => '$n سؤالًا',
  };

  /// A subject's short name (same words as the Night Battle names).
  String subjectName(FSubject s) => switch (s) {
    FSubject.maths => _t('الرياضيات', 'Maths', 'Maths'),
    FSubject.physics => _t('الفيزياء', 'Physique', 'Physics'),
    FSubject.chemistry => _t('الكيمياء', 'Chimie', 'Chemistry'),
    FSubject.svt => _t('علوم الطبيعة والحياة', 'SVT', 'Natural sciences'),
    FSubject.arabic => _t('العربية', 'Arabe', 'Arabic'),
    FSubject.french => _t('الفرنسية', 'Français', 'French'),
    FSubject.english => _t('الإنجليزية', 'Anglais', 'English'),
    FSubject.philosophy => _t('الفلسفة', 'Philosophie', 'Philosophy'),
    FSubject.historyGeo => _t(
      'التاريخ والجغرافيا',
      'Histoire-géo',
      'History-geography',
    ),
    FSubject.islamic => _t(
      'العلوم الإسلامية',
      'Sciences islamiques',
      'Islamic studies',
    ),
    FSubject.tamazight => _t('الأمازيغية', 'Tamazight', 'Tamazight'),
    // مواد أخرى = "other subjects"
    FSubject.general => _t('مواد أخرى', 'Autres matières', 'Other subjects'),
  };

  // Challenge setup (founder 9 Dec): 3 short steps. ALL Arabic: NEEDS NATIVE CHECK.
  // Step 1 "Subject"
  String get challengeStepSubject => _t('المادة', 'Matière', 'Subject');
  // منوّع = "Mixed" (questions from all my subjects)
  String get challengeMixed => _t('منوّع', 'Mélange', 'Mixed');
  // "Questions from all your subjects"
  String get challengeMixedNote => _t(
    'أسئلة من كل موادك',
    'Des questions de toutes tes matières',
    'Questions from all your subjects',
  );
  // Step 2 "Chapters" (الفصول: the school word for the bac chapters)
  String get challengeStepTopics => _t('الفصول', 'Chapitres', 'Topics');
  // "All chapters"
  String get challengeAllTopics =>
      _t('كل الفصول', 'Tous les chapitres', 'All topics');
  // Step 3 "Number of questions"
  String get challengeStepCount =>
      _t('عدد الأسئلة', 'Nombre de questions', 'Number of questions');
  // "N questions available" (fewer than asked)
  String challengeAvailable(int n) => _t(
    switch (n) {
      1 => 'سؤال واحد متاح',
      2 => 'سؤالان متاحان',
      >= 3 && <= 10 => '$n أسئلة متاحة',
      _ => '$n سؤالًا متاحًا',
    },
    n == 1 ? '1 question disponible' : '$n questions disponibles',
    n == 1 ? '1 question available' : '$n questions available',
  );
  // "The challenge will have N questions"
  String challengeWillHave(int n) => _t(
    'سيكون التحدي من ${arQuestions(n)}',
    'Le défi aura $n questions',
    'The challenge will have $n questions',
  );
  // "Play first, then send the challenge"
  String get playFirst => _t(
    'العب أولًا، ثم أرسل التحدي',
    "Joue d'abord, puis envoie le défi",
    'Play first, then send the challenge',
  );
  String get sendChallenge =>
      _t('أرسل التحدي', 'Envoyer le défi', 'Send the challenge');
  // "This challenge has ended (48 h)"
  String get challengeEnded => _t(
    'انتهى هذا التحدي (48 ساعة)',
    'Ce défi est terminé (48 h)',
    'This challenge has ended (48 h)',
  );
  String get rematch => _t('جولة أخرى', 'Revanche', 'Rematch');
  // "Sending the challenge needs internet"
  String get challengeNeedsNet => _t(
    'يلزم الإنترنت لإرسال التحدي',
    'Il faut internet pour envoyer le défi',
    'Sending the challenge needs internet',
  );
  // "Not enough questions from this chapter on your phone yet. Download its lessons first."
  String get challengeNoQuestions => _t(
    'لا توجد أسئلة كافية من هذا الفصل على هاتفك بعد. حمّل دروسه أولًا.',
    "Pas assez de questions de ce chapitre sur ton téléphone. Télécharge ses leçons d'abord.",
    'Not enough questions from this chapter on your phone yet. Download its lessons first.',
  );
  // "Waiting for your friend"
  String get waitingFriend =>
      _t('في انتظار صديقك', 'En attente de ton ami', 'Waiting for your friend');
  // Share text: "Fhemt challenge: 4/5. Can you beat me?"
  String challengeShareText(int score, int n) => _t(
    'تحدٍّ في فهمت: $score/$n. هل تتفوّق عليّ؟',
    'Défi Fhemt : $score/$n. Tu me bats ?',
    'Fhemt challenge: $score/$n. Can you beat me?',
  );
  // "Open the challenge" (link from a friend)
  String get openChallenge =>
      _t('افتح التحدي', 'Ouvrir le défi', 'Open the challenge');

  // ابدأ بدون حساب = "Start without an account" (guest)
  String get startAsGuest =>
      _t('ابدأ بدون حساب', 'Commencer sans compte', 'Start without an account');
  // "Connect to the internet once to start."
  String get connectOnce => _t(
    'اتصل بالإنترنت مرة واحدة للبدء.',
    'Connecte-toi à internet une fois pour commencer.',
    'Connect to the internet once to start.',
  );
  // ابدأ = "Start" (first screen, starts as a guest; no Google here)
  String get startNow => _t('ابدأ', 'Commencer', 'Start');
  // "Already have an account? Sign in" (small link, first screen)
  String get haveAccountSignIn => _t(
    'لديك حساب؟ سجّل الدخول',
    'Déjà un compte ? Se connecter',
    'Already have an account? Sign in',
  );
  // مرحبًا بعودتك = "Welcome back" (sign-in screen title)
  String get welcomeBack => _t('مرحبًا بعودتك', 'Bon retour', 'Welcome back');
  // "Sign in with the account you used before. Your progress comes back."
  String get signInBackBody => _t(
    'سجّل الدخول بالحساب الذي استعملته من قبل، وسيعود تقدّمك.',
    'Connecte-toi avec le compte que tu utilisais avant : ta progression revient.',
    'Sign in with the account you used before. Your progress comes back.',
  );
  // "We couldn't start right now. Check your internet and try again."
  // (first screen; no Google mention)
  String get startFailed => _t(
    'تعذّر البدء الآن. تحقّق من الإنترنت وحاول مجددًا.',
    'Impossible de commencer pour le moment. Vérifie ta connexion et réessaie.',
    "We couldn't start right now. Check your internet and try again.",
  );
  // حاول مجددًا = "Try again"
  String get tryAgain => _t('حاول مجددًا', 'Réessayer', 'Try again');
  // "Notifications are off for Fhemt, so the reminder can't ring. Turn them
  // on in Settings." (after the student refused the Android permission)
  String get notifOff => _t(
    'الإشعارات متوقفة لتطبيق فهمت، لذلك لن يرنّ التذكير. فعّلها من الإعدادات.',
    "Les notifications de Fhemt sont désactivées : le rappel ne peut pas sonner. Active-les dans les réglages.",
    "Notifications are off for Fhemt, so the reminder can't ring. Turn them on in Settings.",
  );
  // "One moment…" (calm line while the first start checks the phone)
  String get oneMoment => _t('لحظة من فضلك…', 'Un instant…', 'One moment…');
  // "Code" (small grey error code under a failure, for support)
  String errorCode(String code) => _t('رمز: $code', 'Code : $code', 'Code: $code');
  // "Couldn't start right now. Try again or use Google."
  String get guestFailed => _t(
    'تعذّر البدء الآن. حاول مجددًا أو استعمل Google.',
    'Impossible de commencer maintenant. Réessaie ou utilise Google.',
    "Couldn't start right now. Try again or use Google.",
  );
  // "Saved: your progress is now linked to Google."
  String get progressSaved => _t(
    'تم الحفظ: تقدّمك مرتبط الآن بحساب Google.',
    "C'est fait : ta progression est reliée à Google.",
    'Saved: your progress is now linked to Google.',
  );
  // "This Google account already has a Fhemt account. Your progress stays on
  // this phone and you can keep studying as a guest." (calm, no fear)
  String get googleTaken => _t(
    'حساب Google هذا لديه حساب فهمت آخر. تقدّمك باقٍ على هذا الهاتف ويمكنك مواصلة الدراسة كضيف.',
    'Ce compte Google a déjà un compte Fhemt. Ta progression reste sur ce téléphone et tu peux continuer en invité.',
    'This Google account already has a Fhemt account. Your progress stays on this phone and you can keep studying as a guest.',
  );
  // أنت ضيف = "You are a guest"
  String get guestSignOutTitle =>
      _t('أنت تدرس كضيف', 'Tu étudies en invité', "You're studying as a guest");
  // "If you sign out, this progress can't be brought back. Save it with Google first."
  String get guestSignOutBody => _t(
    'إذا سجّلت الخروج، لا يمكن استرجاع هذا التقدّم. احفظه مع Google أولًا.',
    "Si tu te déconnectes, cette progression ne pourra pas être récupérée. Garde-la avec Google d'abord.",
    "If you sign out, this progress can't be brought back. Save it with Google first.",
  );
  // "Save with Google"
  String get saveWithGoogle =>
      _t('احفظ مع Google', 'Garder avec Google', 'Save with Google');
  // "Sign out anyway"
  String get signOutAnyway => _t(
    'تسجيل الخروج رغم ذلك',
    'Me déconnecter quand même',
    'Sign out anyway',
  );
  // "This week"
  String get thisWeek => _t('هذا الأسبوع', 'Cette semaine', 'This week');
  // "N min" / "N answers"
  String minutesStat(int n) => _t('$n دقيقة', '$n min', '$n min');
  String answersStat(int n) => _t('$n إجابة', '$n réponses', '$n answers');
  // أطول سلسلة إجابات صحيحة = "longest run of right answers" (best combo)
  String bestCombo(int n) => _t(
    'أطول سلسلة إجابات صحيحة: $n',
    'Meilleur combo : $n',
    'Best combo: $n',
  );
  // طريقي إلى البكالوريا = "my road to the bac" («مسار» avoided: Egypt's
  // bac tracks)
  String get bacJourney => _t(
    'طريقي إلى البكالوريا',
    'Mon chemin vers le bac',
    'My road to the bac',
  );
  // "Gold chapters: N/M"
  String goldUnits(int a, int b) => _t(
    'وحدات ذهبية: $a/$b',
    'Chapitres en or : $a/$b',
    'Gold chapters: $a/$b',
  );
  // الأوسمة = "badges" (one = وسام)
  String get badges => _t('الأوسمة', 'Badges', 'Badges');
  // "Next: how to earn it"
  String get nextBadges =>
      _t('الأوسمة القادمة', 'Prochains badges', 'Next badges');
  // الرابطة = "the league" («الدوري» is not used in Algeria)
  String get league => _t('الرابطة', 'Ligue', 'League');
  // "Gold league"
  String get leagueGold => _t('الرابطة الذهبية', 'Ligue or', 'Gold league');
  // "Rank N of 30 this week"
  String leagueRank(int n, int of) => _t(
    'المرتبة $n من $of هذا الأسبوع',
    '$n e sur $of cette semaine',
    'Rank $n of $of this week',
  );
  // "Friends"
  String get friends => _t('الأصدقاء', 'Amis', 'Friends');
  // "Add by link, code or QR (max 5)"
  String get addFriendHow => _t(
    'أضف صديقًا برابط أو رمز أو رمز QR (5 كحد أقصى)',
    'Ajoute par lien, code ou QR (5 max)',
    'Add by link, code or QR (max 5)',
  );
  String get myCode => _t('رمزي', 'Mon code', 'My code');
  String get scanQr => _t('مسح رمز QR', 'Scanner un QR', 'Scan QR');
  String get shareLink => _t('مشاركة الرابط', 'Partager le lien', 'Share link');
  // "Friend streak: N days"
  String friendStreak(int n) => _t(
    'سلسلة مشتركة: ${arDays(n)}',
    'Série commune : $n j',
    'Friend streak: $n days',
  );
  // "My group"
  String get myGroup => _t('مجموعتي', 'Mon groupe', 'My group');
  // "Members: N/8"
  String members(int n, int max) =>
      _t('الأعضاء: $n/$max', 'Membres : $n/$max', 'Members: $n/$max');
  // "Others see: your username, avatar and badges only"
  String get othersSee => _t(
    'يرى الآخرون: اسم المستخدم والصورة الرمزية والأوسمة فقط',
    'Les autres voient : pseudo, avatar et badges seulement',
    'Others see: your username, avatar and badges only',
  );
  // Settings rows
  String get settings => _t('الإعدادات', 'Réglages', 'Settings');
  String get language => _t('اللغة', 'Langue', 'Language');
  String get notifications => _t('الإشعارات', 'Notifications', 'Notifications');
  // "Reminder time"
  String get reminderTime =>
      _t('وقت التذكير', 'Heure du rappel', 'Reminder time');
  // التشغيل التلقائي = "autoplay"
  String get autoplay => _t('التشغيل التلقائي', 'Lecture auto', 'Autoplay');
  // "Wi-Fi only" (Wi-Fi kept in Latin letters, as Algerian operators do)
  String get wifiOnly => _t('Wi-Fi فقط', 'Wi-Fi seulement', 'Wi-Fi only');
  // توفير البيانات = "data saver" (the Android label)
  String get dataSaver =>
      _t('توفير البيانات', 'Économie de données', 'Data saver');
  // "Data used: N MB today, M MB this month"
  String dataMeter(int today, int month) => _t(
    'الاستهلاك: $today MB اليوم، $month MB هذا الشهر',
    'Données : $today Mo aujourd’hui, $month Mo ce mois',
    'Data: $today MB today, $month MB this month',
  );
  // "Download everything"
  String get downloadAll =>
      _t('تحميل الكل', 'Tout télécharger', 'Download everything');
  // اعرض الكل = "show all" (open every feature now)
  String get showEverything =>
      _t('اعرض الكل', 'Tout afficher', 'Show me everything');
  // "Report and block"
  String get reportBlock =>
      _t('الإبلاغ والحظر', 'Signaler et bloquer', 'Report and block');
  // "Delete account"
  String get deleteAccount =>
      _t('حذف الحساب', 'Supprimer le compte', 'Delete account');
  // "Guest" label
  String get guest => _t('ضيف', 'Invité', 'Guest');
  // Notification kinds
  String get notifDaily =>
      _t('تحدي اليوم', 'Défi du jour', "Today's challenge");
  String get notifStreak => _t('السلسلة', 'Série', 'Streak');
  // Practice / papers of the subjects whose results stay on the phone.
  // TODO(native-check): "Saved on this phone only."
  String get savedOnPhoneOnly => _t(
    'محفوظ على هذا الهاتف فقط.',
    'Enregistré sur ce téléphone seulement.',
    'Saved on this phone only.',
  );
  // TODO(native-check): "Downloads the first time you open it"
  String get downloadsOnOpen => _t(
    'يُحمَّل عند أول فتح',
    'Se télécharge à la première ouverture',
    'Downloads the first time you open it',
  );
  // "Bac style (Fhemt)": the wording the content itself uses
  String get bacStyle => _t('على نمط البكالوريا (فهمت)', 'Style bac (Fhemt)', 'Bac style (Fhemt)');
  // TODO(native-check): "Could not download this. Check your connection."
  String get assessLoadFailed => _t(
    'تعذّر التحميل. تحقّق من اتصالك بالإنترنت.',
    'Téléchargement impossible. Vérifie ta connexion.',
    'Could not download this. Check your connection.',
  );
  String get notifLive => _t('المباشر', 'Direct', 'Live');
  String get notifChannels => _t('القنوات', 'Chaînes', 'Channels');
}
