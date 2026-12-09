import 'package:flutter/widgets.dart';

/// Night Battle texts (its own file so other screens' work does not clash
/// with it). Same pattern as fhemt_strings.dart: `_t(Arabic, French,
/// English)`; the English is the meaning of the Arabic.
///
/// ARABIC RULES (docs/claude/ARABIC_GLOSSARY.md): simple Fusha, official
/// Algerian school words, Western digits.
/// - ALL Arabic here: NEEDS NATIVE CHECK.
class NbStrings {
  const NbStrings(this.lang);

  /// 'ar', 'fr' or 'en'.
  final String lang;

  static NbStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return NbStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ------------------------------------------------------------- Names
  // سهرة المنافسة = "competition evening" (same as fhemt_strings).
  String get title => _t('سهرة المنافسة', 'Night Battle', 'Night Battle');
  // ليلة البكالوريا = "bac night" (Thursday, all subjects mixed)
  String get bacNight => _t('ليلة البكالوريا 🔥', 'Nuit du bac 🔥', 'Bac Night 🔥');
  // لكل الشعب = "for all streams" (the shared Tuesday game)
  String get sharedNight =>
      _t('سهرة مشتركة لكل الشعب', 'Soirée commune à toutes les filières', 'Shared night, all streams');

  String subject(String key) => switch (key) {
    'maths' => _t('الرياضيات', 'Maths', 'Maths'),
    'physics' => _t('الفيزياء', 'Physique', 'Physics'),
    'chemistry' => _t('الكيمياء', 'Chimie', 'Chemistry'),
    'svt' => _t('علوم الطبيعة والحياة', 'SVT', 'Natural sciences'),
    'technology' => _t('التكنولوجيا', 'Technologie', 'Technology'),
    'hg' => _t('التاريخ والجغرافيا', 'Histoire-géo', 'History-geography'),
    'english' => _t('الإنجليزية', 'Anglais', 'English'),
    'arabic' => _t('العربية', 'Arabe', 'Arabic'),
    'french' => _t('الفرنسية', 'Français', 'French'),
    // كل المواد = "all subjects"
    'mixed' => _t('كل المواد', 'Toutes les matières', 'All subjects'),
    _ => _t('مواد البكالوريا', 'Matières du bac', 'Bac subjects'),
  };

  // "15 questions"
  // 3-10 أسئلة, 11+ سؤالًا
  String questions(int n) =>
      _t(n >= 3 && n <= 10 ? '$n أسئلة' : '$n سؤالًا', '$n questions', '$n questions');
  // "Tonight at 20:30"
  String tonightAt(String hhmm) => _t('الليلة على $hhmm', 'Ce soir à $hhmm', 'Tonight at $hhmm');
  // "Starts in"
  String get startsIn => _t('يبدأ بعد', 'Commence dans', 'Starts in');
  // "Live now"
  String get liveNow => _t('مباشر الآن', 'En direct', 'Live now');
  String get open => _t('افتح', 'Ouvrir', 'Open');
  // "Enter the battle" (lobby is open)
  String get enter => _t('ادخل المنافسة', 'Entrer', 'Enter');
  // "Opens 10 minutes before"
  String get opensBefore => _t(
    'تفتح القاعة قبل 10 دقائق من البداية',
    'La salle ouvre 10 minutes avant',
    'The room opens 10 minutes before',
  );
  // ذكّرني الليلة = "remind me tonight"
  String get remindTonight => _t('ذكّرني الليلة', 'Me rappeler ce soir', 'Remind me tonight');
  // ذكّرني = "remind me" (Home card / spotlight: tonight's game)
  String get remindMe => _t('ذكّرني', 'Me rappeler', 'Remind me');
  // التذكير على 20:20 = "the reminder at 20:20" (it is on)
  String reminderSet(String hhmm) =>
      _t('التذكير على $hhmm', 'Rappel à $hhmm', 'Reminder set $hhmm');
  // كل ليلة = "every night"
  String get remindEveryNight => _t('ذكّرني كل ليلة', 'Me rappeler chaque soir', 'Remind me every night');
  String get remindHint => _t(
    'تذكير واحد قبل البداية بـ 10 دقائق',
    'Un seul rappel 10 minutes avant',
    'One reminder 10 minutes before',
  );
  // "No Night Battle tonight"
  String get noGame => _t('لا توجد سهرة منافسة الليلة', 'Pas de Night Battle ce soir', 'No Night Battle tonight');
  String get noGameHint => _t(
    'عد غدًا على 20:30',
    'Reviens demain à 20:30',
    'Come back tomorrow at 20:30',
  );
  // "No Night Battle on Friday. See you Saturday."
  String get friday => _t(
    'لا منافسة يوم الجمعة. نلتقي يوم السبت على 20:30',
    'Pas de Night Battle le vendredi. Rendez-vous samedi à 20:30',
    'No Night Battle on Friday. See you Saturday at 20:30',
  );
  String get offline => _t(
    'لا يوجد اتصال بالإنترنت. المنافسة تحتاج إلى الإنترنت',
    'Pas de connexion. Le Night Battle a besoin d’internet',
    'No connection. Night Battle needs the internet',
  );
  String get retry => _t('أعد المحاولة', 'Réessayer', 'Try again');
  String get notAvailable => _t(
    'سهرة المنافسة غير متاحة بعد',
    'Le Night Battle n’est pas encore disponible',
    'Night Battle is not available yet',
  );
  String get rules => _t(
    'سؤال في كل شاشة. كلما أجبت أسرع ربحت نقاطًا أكثر. لا نقاط سالبة.',
    'Une question par écran. Plus tu réponds vite, plus tu gagnes de points. Jamais de points négatifs.',
    'One question per screen. The faster you answer, the more points. Never negative.',
  );
  // "players waiting" (only a real number >= 50, sent by the server)
  String playersWaiting(int n) => _t('$n لاعبًا في الانتظار', '$n joueurs en attente', '$n players waiting');
  String get waitingStart => _t('في انتظار البداية…', 'En attente du début…', 'Waiting for the start…');

  // -------------------------------------------------------------- Game
  String get connecting => _t('جارٍ الاتصال…', 'Connexion…', 'Connecting…');
  String get reconnecting => _t('انقطع الاتصال، نعيد الاتصال…', 'Connexion perdue, on se reconnecte…', 'Connection lost, reconnecting…');
  String questionOf(int i, int n) => _t('السؤال $i من $n', 'Question $i sur $n', 'Question $i of $n');
  // "Read the question"
  String get readFirst => _t('اقرأ السؤال…', 'Lis la question…', 'Read the question…');
  // "Answer locked ✓"
  String get locked => _t('تم تثبيت إجابتك ✓', 'Réponse verrouillée ✓', 'Answer locked ✓');
  String get timeUp => _t('انتهى الوقت', 'Temps écoulé', 'Time is up');
  String get waitReveal => _t('لحظة… الإجابة الصحيحة قادمة', 'Un instant… la bonne réponse arrive', 'One moment… the right answer is coming');
  // "Only 18% got it"
  String gotIt(int pct) => pct < 40
      ? _t('$pct% فقط أجابوا صحيحًا 😳', 'Seulement $pct% ont trouvé 😳', 'Only $pct% got it 😳')
      : _t('$pct% أجابوا صحيحًا 💪', '$pct% ont trouvé 💪', '$pct% got it 💪');
  String plusPoints(int p) => '+$p';
  String get points => _t('نقطة', 'points', 'points');
  String get rank => _t('الترتيب', 'Rang', 'Rank');
  String get score => _t('النقاط', 'Score', 'Score');
  String get top5 => _t('أفضل 5', 'Top 5', 'Top 5');
  // username inside an Arabic line: kept left-to-right
  static String _u(String name) => '\u2066$name\u2069';
  // "You're #12 of 340" (no "of N" when the server sends no count: fewer than 50 players)
  String youAre(int r, int? n) => n == null
      ? _t('أنت رقم $r', 'Tu es n°$r', 'You’re #$r')
      : _t('أنت رقم $r من $n', 'Tu es n°$r sur $n', 'You’re #$r of $n');
  // "3 points to pass swift_comet42"
  String toPass(int gap, String name) => _t(
    'باقي $gap نقطة لتتجاوز ${_u(name)}',
    'Encore $gap points pour dépasser ${_u(name)}',
    '$gap points to pass ${_u(name)}',
  );
  // "You lead calm_prism07 by 12 points"
  String lead(int gap, String name) => _t(
    'تتقدّم على ${_u(name)} بـ $gap نقطة',
    'Tu devances ${_u(name)} de $gap points',
    'You lead ${_u(name)} by $gap points',
  );
  // "incl. 50 speed bonus"
  String speedBonus(int p) => _t('منها $p مكافأة سرعة ⚡', 'dont $p de bonus vitesse ⚡', 'incl. $p speed bonus ⚡');
  String get top10 => _t('أفضل 10', 'Top 10', 'Top 10');
  String streak(int n) => _t('$n متتالية 🔥', '$n de suite 🔥', '$n in a row 🔥');
  String get you => _t('أنت', 'Toi', 'You');

  // Round cards. "core" is a normal round: never the bac badge.
  String round(String name) => switch (name) {
    'warmup' => _t('الإحماء', 'Échauffement', 'Warm-up'),
    'bac' => _t('جولة البكالوريا 📜', 'Manche du bac 📜', 'Bac round 📜'),
    // جولة الأساسيات = "basics round"
    'core' => _t('جولة الأساسيات', 'Manche des bases', 'Core round'),
    'final' => _t('الجولة النهائية', 'Finale', 'Final round'),
    'golden' => _t('السؤال الذهبي ⭐', 'Question en or ⭐', 'Golden question ⭐'),
    _ => _t('جولة', 'Manche', 'Round'),
  };
  String roundHint(String name) => switch (name) {
    'warmup' => _t('أسئلة سهلة للبداية', 'Des questions faciles pour commencer', 'Easy questions to start'),
    'bac' => _t('أسئلة من البكالوريا الحقيقية', 'De vraies questions du bac', 'Real bac questions'),
    'core' => _t('أسئلة من دروس البرنامج', 'Des questions du programme', 'Questions from the programme'),
    'final' => _t('الأصعب، والنقاط مضاعفة', 'Les plus dures, points doublés', 'The hardest, double points'),
    'golden' => _t('سؤال واحد، النقاط ×3', 'Une question, points ×3', 'One question, points ×3'),
    _ => '',
  };
  String mult(int m) => _t('النقاط ×$m', 'Points ×$m', 'Points ×$m');
  // "Bac 2019"
  String bacYear(int y) => _t('بكالوريا $y', 'Bac $y', 'Bac $y');

  // reactions
  String get muteReactions => _t('إخفاء التفاعلات', 'Masquer les réactions', 'Hide reactions');
  String get unmuteReactions => _t('إظهار التفاعلات', 'Afficher les réactions', 'Show reactions');
  String get sendReaction => _t('أرسل تفاعلًا', 'Envoyer une réaction', 'Send a reaction');

  // errors
  String error(String code) => switch (code) {
    'auth' => _t('سجّل الدخول للمشاركة', 'Connecte-toi pour jouer', 'Sign in to play'),
    'not_eligible' => _t(
      'سهرة المنافسة لتلاميذ البكالوريا فقط',
      'Le Night Battle est réservé aux élèves de terminale',
      'Night Battle is for bac students only',
    ),
    'closed' => _t(
      'فات وقت الدخول الليلة (بعد السؤال الذهبي). نلتقي غدًا!',
      'Trop tard pour entrer ce soir (après la question en or). À demain !',
      'Too late to join tonight (after the golden question). See you tomorrow!',
    ),
    'replaced' => _t(
      'فتحت المنافسة على جهاز آخر',
      'Tu as ouvert le Night Battle sur un autre appareil',
      'You opened Night Battle on another device',
    ),
    'no_game' => _t('المنافسة غير جاهزة بعد', 'La partie n’est pas encore prête', 'The game is not ready yet'),
    _ => _t('حدث خطأ. أعد المحاولة', 'Une erreur est survenue. Réessaie', 'Something went wrong. Try again'),
  };

  // ----------------------------------------------------------- Results
  String get results => _t('النتائج', 'Résultats', 'Results');
  // "You finished 12th of 340"
  String finished(int r, int n) =>
      _t('ترتيبك $r من $n', 'Tu finis $r sur $n', 'You finished $r of $n');
  // "Better than 72% of players"
  String betterThan(int pct) => _t(
    'أفضل من $pct% من اللاعبين',
    'Mieux que $pct% des joueurs',
    'Better than $pct% of players',
  );
  // when the server sends no player count
  String finishedRank(int r) => _t('ترتيبك $r', 'Tu finis n°$r', 'You finished #$r');
  // أفضل نتيجة = "best score" (kept on this phone)
  String personalBest(int b) => _t('أفضل نتيجة لك: $b', 'Ton record : $b', 'Your personal best: $b');
  String get newBest => _t('رقم قياسي شخصي جديد! 🎉', 'Nouveau record personnel ! 🎉', 'New personal best! 🎉');
  String leaguePoints(int p) => _t('+$p نقطة في الدوري', '+$p points de ligue', '+$p league points');
  // شاركت في ليلة البكالوريا = "you took part in Bac Night"
  String get bacNightPlayed =>
      _t('شاركت في ليلة البكالوريا 🔥', 'Tu as joué la Nuit du bac 🔥', 'You played Bac Night 🔥');
  String get bacNightTop10 =>
      _t('من أفضل 10 في ليلة البكالوريا 🏆', 'Top 10 de la Nuit du bac 🏆', 'Bac Night top 10 🏆');
  String correctCount(int c, int n) => _t('$c/$n صحيحة', '$c/$n justes', '$c/$n right');
  String get golden => _t('السؤال الذهبي', 'Question en or', 'Golden question');
  String get goldenOk => _t('السؤال الذهبي ✓', 'Question en or ✓', 'Golden question ✓');
  String get byRound => _t('النقاط حسب الجولة', 'Points par manche', 'Points by round');
  String get podium => _t('المنصة', 'Podium', 'Podium');
  String get top50 => _t('أفضل 50', 'Top 50', 'Top 50');
  // معركة الولايات = "battle of the wilayas": averages only, never a name
  String get wilayaBattle => _t('معركة الولايات', 'Bataille des wilayas', 'Wilaya battle');
  String get wilayaHint => _t(
    'معدّل أفضل 20 لاعبًا في كل ولاية',
    'Moyenne des 20 meilleurs joueurs de chaque wilaya',
    'Average of the top 20 players of each wilaya',
  );
  String get myReport => _t('تقريري', 'Mon rapport', 'My report');
  String get notPlayed => _t(
    'لم تشارك في هذه المنافسة',
    'Tu n’as pas joué cette partie',
    'You did not play this game',
  );
  String get done => _t('تم', 'Terminé', 'Done');

  // ------------------------------------------------------------ Report
  // "Questions I missed"
  String get missed => _t('الأسئلة التي فاتتني', 'Questions ratées', 'Questions I missed');
  String get noMissed => _t('لم تفُتك أي إجابة. ممتاز!', 'Aucune erreur. Bravo !', 'Nothing missed. Well done!');
  String get rightAnswer => _t('الإجابة الصحيحة', 'Bonne réponse', 'Right answer');
  String get solution => _t('الحل', 'Solution', 'Solution');
  String get reportNotReady => _t(
    'التقرير قيد التحضير. أعد المحاولة بعد دقيقة',
    'Le rapport se prépare. Réessaie dans une minute',
    'The report is being prepared. Try again in a minute',
  );

  // ------------------------------------------------------------ Replay
  // The label is always on screen during a replay.
  String get replayLabel => _t(
    'إعادة: سهرة منافسة البارحة (ليست مباشرة، بدون ترتيب)',
    'Rediffusion : Night Battle d’hier (pas en direct, sans classement)',
    'Replay: yesterday’s Night Battle (not live, no ranking)',
  );
  String get replayShort => _t('إعادة سهرة البارحة', 'Rediffusion d’hier', 'Yesterday’s replay');
  String replayUntil(String hhmm) => _t(
    'متاحة حتى $hhmm',
    'Disponible jusqu’à $hhmm',
    'Available until $hhmm',
  );
  String get play => _t('العب', 'Jouer', 'Play');
  String get next => _t('التالي', 'Suivant', 'Next');
  String get replayOver => _t('انتهت مدة الإعادة', 'La rediffusion est terminée', 'The replay is over');
  String replayDone(int c, int n) => _t(
    'أنهيت الإعادة: $c/$n صحيحة',
    'Rediffusion terminée : $c/$n justes',
    'Replay finished: $c/$n right',
  );
  String get notRanked => _t('الإعادة لا تدخل في الترتيب', 'La rediffusion ne compte pas au classement', 'Replays are not ranked');
}
