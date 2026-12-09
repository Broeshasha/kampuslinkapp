import 'package:flutter/widgets.dart';

import '../../data/games/game_bot.dart';
import '../../data/games/world_builder.dart';

/// Texts of the games (world map, levels, bot, episode cards).
///
/// HOW TO READ THIS FILE (for the founder): every text is
/// `_t(Arabic, French, English)`; the English is the meaning of the Arabic.
/// ALL Arabic here: simple Fusha, Western digits, NEEDS NATIVE CHECK.
/// «اختبار» is avoided (in Algeria it means a term exam).
/// The bot is ALWAYS called a bot. It never mocks the student.
class GamesStrings {
  const GamesStrings(this.lang);

  final String lang;

  static GamesStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return GamesStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ------------------------------------------------------------ Study tabs
  // NEEDS NATIVE CHECK: الدروس = "the lessons"
  String get tabLessons => _t('الدروس', 'Leçons', 'Lessons');
  // NEEDS NATIVE CHECK: العب = "play"
  String get tabPlay => _t('العب', 'Jouer', 'Play');

  // ------------------------------------------------------------------ Map
  // NEEDS NATIVE CHECK: العالم 2 = "world 2"
  String world(int n) => _t('العالم $n', 'Monde $n', 'World $n');
  // NEEDS NATIVE CHECK: المستوى 3 = "level 3"
  String level(int n) => _t('المستوى $n', 'Niveau $n', 'Level $n');
  // NEEDS NATIVE CHECK: "World 2 · Level 3"
  String worldLevel(int w, int l) => '${world(w)} · ${level(l)}';
  // NEEDS NATIVE CHECK: العب = "play"
  String get play => _t('العب', 'Jouer', 'Play');
  // NEEDS NATIVE CHECK: "real bac exercise"
  String get realBac =>
      _t('تمرين بكالوريا حقيقي', 'Vrai exercice du bac', 'Real bac exercise');
  // NEEDS NATIVE CHECK: "Read one lesson of this chapter, or get a star on
  // 5 levels of the world before."
  String get lockedWhy => _t(
    'اقرأ درسًا من هذا الفصل، أو اربح نجمة في 5 مستويات من العالم السابق.',
    'Lis une leçon de ce chapitre, ou gagne une étoile sur 5 niveaux du monde d’avant.',
    'Read one lesson of this chapter, or get a star on 5 levels of the world before.',
  );
  // NEEDS NATIVE CHECK: "Win a star on the level before"
  String get levelLockedWhy => _t(
    'اربح نجمة في المستوى السابق أولًا',
    'Gagne d’abord une étoile au niveau d’avant',
    'Win a star on the level before first',
  );
  // NEEDS NATIVE CHECK: "N stars of M"
  String starsOf(int n, int m) => _t('$n/$m نجمة', '$n/$m étoiles', '$n/$m stars');
  // NEEDS NATIVE CHECK: "Connect to the internet once to load the games of
  // this subject. Then they work without internet."
  String get needOnline => _t(
    'اتصل بالإنترنت مرة واحدة لتحميل ألعاب هذه المادة، ثم تعمل دون إنترنت.',
    'Connecte-toi une fois pour charger les jeux de cette matière. Ensuite ils marchent sans internet.',
    'Connect to the internet once to load the games of this subject. Then they work offline.',
  );
  // NEEDS NATIVE CHECK: "Download the lessons of this subject first: the
  // games use their questions."
  String get needLessons => _t(
    'حمّل دروس هذه المادة أولًا: الألعاب تستعمل أسئلتها.',
    'Télécharge d’abord les leçons de cette matière : les jeux utilisent leurs questions.',
    'Download the lessons of this subject first: the games use their questions.',
  );
  // NEEDS NATIVE CHECK: "The games of this subject are coming soon."
  String get comingSoon => _t(
    'ألعاب هذه المادة قادمة قريبًا.',
    'Les jeux de cette matière arrivent bientôt.',
    'The games of this subject are coming soon.',
  );
  // NEEDS NATIVE CHECK: "The lessons of this subject are downloading. The
  // games come right after."
  String get lessonsDownloading => _t(
    'دروس هذه المادة قيد التحميل. الألعاب تأتي بعدها مباشرة.',
    'Les leçons de cette matière se téléchargent. Les jeux arrivent juste après.',
    'The lessons of this subject are downloading. The games come right after.',
  );
  // NEEDS NATIVE CHECK: "Lessons: 5/19"
  String lessonsProgress(int done, int total) =>
      _t('الدروس: $done/$total', 'Leçons : $done/$total', 'Lessons: $done/$total');
  // NEEDS NATIVE CHECK: "We are getting the games of this subject ready…"
  String get gamesPreparing => _t(
    'نحضّر ألعاب هذه المادة…',
    'On prépare les jeux de cette matière…',
    'Getting the games of this subject ready…',
  );
  // NEEDS NATIVE CHECK: "The games of this subject did not load. Check the
  // internet and try again."
  String get gamesFailed => _t(
    'لم يتم تحميل ألعاب هذه المادة. تحقّق من الإنترنت وأعد المحاولة.',
    'Les jeux de cette matière ne se sont pas chargés. Vérifie ta connexion et réessaie.',
    'The games of this subject did not load. Check your internet and try again.',
  );
  // NEEDS NATIVE CHECK: "Retry"
  String get retry => _t('أعد المحاولة', 'Réessayer', 'Retry');

  // Mode names. NEEDS NATIVE CHECK (all):
  String mode(LevelMode m) => switch (m) {
    // إحماء = "warm-up"
    LevelMode.warmUp => _t('إحماء', 'Échauffement', 'Warm-up'),
    // صح أم خطأ بسرعة = "true or false, fast"
    LevelMode.speedTf => _t('صح أم خطأ بسرعة', 'Vrai ou faux rapide', 'Speed true/false'),
    // حساب ومفاهيم = "calculations and ideas"
    LevelMode.classic => _t('حساب ومفاهيم', 'Calculs et notions', 'Calculations & ideas'),
    // جد الخطأ = "find the mistake"
    LevelMode.findMistake => _t('جد الخطأ', 'Trouve l’erreur', 'Find the mistake'),
    // البقاء: 3 أخطاء = "survival: 3 mistakes"
    LevelMode.survival => _t('البقاء: 3 أخطاء', 'Survie : 3 erreurs', 'Survival: 3 mistakes'),
    // استراحة سهلة = "easy break"
    LevelMode.breather => _t('استراحة سهلة', 'Pause facile', 'Easy breather'),
    // سباق دقيقتين = "two-minute race"
    LevelMode.timeAttack => _t('سباق دقيقتين', 'Contre la montre 2 min', 'Time attack: 2 min'),
    // الزعيم = "the boss"
    LevelMode.boss => _t('الزعيم', 'Boss', 'Boss'),
  };

  // One line under the mode in the start sheet. NEEDS NATIVE CHECK (all):
  String modeHow(LevelMode m) => switch (m) {
    LevelMode.warmUp => _t('أسئلة سهلة للبداية.', 'Des questions faciles pour commencer.', 'Easy questions to start.'),
    LevelMode.speedTf => _t(
      'سؤال وجواب: هل الجواب صحيح؟ 10 ثوانٍ لكل واحد.',
      'Une question et une réponse : vrai ou faux ? 10 s chacune.',
      'A question and an answer: is it right? 10 s each.',
    ),
    LevelMode.classic => _t('أسئلة الفصل، واحدًا تلو الآخر.', 'Les questions du chapitre, une par une.', 'The chapter’s questions, one by one.'),
    LevelMode.findMistake => _t(
      'نعرض عليك جوابًا خاطئًا: اختر الجواب الصحيح.',
      'On te montre une réponse fausse : choisis la bonne.',
      'You see a wrong answer: pick the right one.',
    ),
    LevelMode.survival => _t(
      'العب حتى 3 أخطاء.',
      'Joue jusqu’à 3 erreurs.',
      'Play until 3 mistakes.',
    ),
    LevelMode.breather => _t('أسئلة سهلة لترتاح قليلًا.', 'Des questions faciles pour souffler.', 'Easy questions to catch your breath.'),
    LevelMode.timeAttack => _t(
      'أكبر عدد من الأجوبة الصحيحة في دقيقتين.',
      'Le plus de bonnes réponses en 2 minutes.',
      'As many right answers as you can in 2 minutes.',
    ),
    LevelMode.boss => _t(
      'أسئلة من امتحانات بكالوريا حقيقية.',
      'Des questions de vrais sujets du bac.',
      'Questions from real bac exams.',
    ),
  };

  // ------------------------------------------------------------ Start sheet
  // NEEDS NATIVE CHECK: "Length"
  String get length => _t('المدة', 'Durée', 'Length');
  String lengthName(GameLength l) => switch (l) {
    // سريع = "quick"
    GameLength.quick => _t('سريع · 5', 'Rapide · 5', 'Quick · 5'),
    // عادي = "normal"
    GameLength.normal => _t('عادي · 10', 'Normal · 10', 'Normal · 10'),
    // طويل = "long"
    GameLength.long => _t('طويل · 15', 'Long · 15', 'Long · 15'),
    // تمرين بكالوريا = "bac exercise"
    GameLength.bacExercise => _t('تمرين بكالوريا', 'Exercice du bac', 'Bac exercise'),
  };
  // NEEDS NATIVE CHECK: "Your opponent"
  String get opponent => _t('منافسك', 'Ton adversaire', 'Your opponent');
  // NEEDS NATIVE CHECK: روبوت فهمت · المستوى 12 = "Fhemt bot · level 12";
  // level 100 = أسطورة البكالوريا "Bac Legend"
  String botName(int level) => level >= GameBot.maxLevel
      ? _t('روبوت فهمت · أسطورة البكالوريا', 'Bot Fhemt · Légende du bac', 'Fhemt bot · Bac Legend')
      : _t('روبوت فهمت · المستوى $level', 'Bot Fhemt · niveau $level', 'Fhemt bot · level $level');
  // NEEDS NATIVE CHECK: "Suggested for you" (never forced)
  String get suggested => _t('مقترح لك', 'Suggéré pour toi', 'Suggested for you');
  // NEEDS NATIVE CHECK: "Easier bot" / "Stronger bot"
  String get easierBot => _t('روبوت أسهل', 'Bot plus facile', 'Easier bot');
  String get strongerBot => _t('روبوت أقوى', 'Bot plus fort', 'Stronger bot');
  // NEEDS NATIVE CHECK: "It is a computer program, not a person."
  String get botIsProgram => _t(
    'إنه برنامج حاسوب، وليس شخصًا.',
    'C’est un programme, pas une personne.',
    'It is a computer program, not a person.',
  );
  // NEEDS NATIVE CHECK: "Quiet bot" (no messages from the bot)
  String get quietBot => _t('روبوت صامت', 'Bot silencieux', 'Quiet bot');
  // NEEDS NATIVE CHECK: "No timer"
  String get noTimer => _t('دون مؤقت', 'Sans chrono', 'No timer');
  // NEEDS NATIVE CHECK: "Questions you already saw give fewer points."
  String get seenFewerPoints => _t(
    'الأسئلة التي رأيتها من قبل تعطي نقاطًا أقل.',
    'Les questions déjà vues rapportent moins de points.',
    'Questions you already saw give fewer points.',
  );

  // ----------------------------------------------------------------- Game
  // NEEDS NATIVE CHECK: صحيح = "right/true", خطأ = "wrong/false"
  String get trueLabel => _t('صحيح', 'Vrai', 'True');
  String get falseLabel => _t('خطأ', 'Faux', 'False');
  // NEEDS NATIVE CHECK: "Is this answer right?"
  String get isItRight => _t('هل هذا الجواب صحيح؟', 'Cette réponse est-elle juste ?', 'Is this answer right?');
  // NEEDS NATIVE CHECK: "Proposed answer"
  String get proposed => _t('الجواب المقترح', 'Réponse proposée', 'Proposed answer');
  // NEEDS NATIVE CHECK: "This answer is wrong. Pick the right one."
  String get fixIt => _t(
    'هذا الجواب خاطئ. اختر الجواب الصحيح.',
    'Cette réponse est fausse. Choisis la bonne.',
    'This answer is wrong. Pick the right one.',
  );
  // NEEDS NATIVE CHECK: "Right answer: X"
  String rightAnswer(String a) => _t('الجواب الصحيح: $a', 'Bonne réponse : $a', 'Right answer: $a');
  // NEEDS NATIVE CHECK: "Right!" / "Not this one" / "Time is up"
  String get right => _t('صحيح!', 'Juste !', 'Right!');
  String get notThis => _t('ليس هذا', 'Pas celle-ci', 'Not this one');
  String get timeUp => _t('انتهى الوقت', 'Temps écoulé', 'Time is up');
  // NEEDS NATIVE CHECK: "You"
  String get you => _t('أنت', 'Toi', 'You');
  // NEEDS NATIVE CHECK: "Next" / "See the result"
  String get next => _t('التالي', 'Suivant', 'Next');
  String get seeResult => _t('النتيجة', 'Résultat', 'See the result');
  // NEEDS NATIVE CHECK: "Lives" (survival)
  String livesLeft(int n) => _t('محاولات متبقية: $n', 'Vies : $n', 'Lives: $n');
  // NEEDS NATIVE CHECK: "Close" (leave the game)
  String get leave => _t('اخرج', 'Quitter', 'Leave');
  // NEEDS NATIVE CHECK: "Leave the game? This game will not count."
  String get leaveAsk => _t(
    'تخرج من اللعبة؟ لن تُحسب هذه اللعبة.',
    'Quitter la partie ? Elle ne comptera pas.',
    'Leave the game? This game will not count.',
  );
  String get stay => _t('أكمل', 'Continuer', 'Keep playing');

  // --------------------------------------------------------------- Result
  // NEEDS NATIVE CHECK: "You won!" / "Draw" / "The bot won this time"
  String get won => _t('فزت!', 'Tu as gagné !', 'You won!');
  String get draw => _t('تعادل', 'Égalité', 'Draw');
  String get botWon => _t('فاز الروبوت هذه المرة', 'Le bot gagne cette fois', 'The bot won this time');
  // NEEDS NATIVE CHECK: "Level done" (no bot shown)
  String get levelDone => _t('انتهى المستوى', 'Niveau terminé', 'Level done');
  // NEEDS NATIVE CHECK: "N right of M"
  String rightOf(int n, int m) => _t('$n صحيحة من $m', '$n justes sur $m', '$n right of $m');
  // NEEDS NATIVE CHECK: "Bot: N right"
  String botRight(int n) => _t('الروبوت: $n صحيحة', 'Bot : $n justes', 'Bot: $n right');
  // NEEDS NATIVE CHECK: "+N points"
  String pointsGained(int n) => _t('+$n نقطة', '+$n points', '+$n points');
  // NEEDS NATIVE CHECK: "The 3rd star can be won on another day."
  String get thirdStarLater => _t(
    'النجمة الثالثة تُربح في يوم آخر.',
    'La 3e étoile se gagne un autre jour.',
    'The 3rd star can be won on another day.',
  );
  // NEEDS NATIVE CHECK: "Get 5 right of 10 for a star."
  String get starHow => _t(
    'نجمة من 50% أجوبة صحيحة، نجمتان من 70%، 3 نجوم من 90%.',
    '1 étoile dès 50 % de justes, 2 dès 70 %, 3 dès 90 %.',
    '1 star from 50% right, 2 from 70%, 3 from 90%.',
  );
  // NEEDS NATIVE CHECK: "Next level" / "Play again" / "Back to the map"
  String get nextLevel => _t('المستوى التالي', 'Niveau suivant', 'Next level');
  String get playAgain => _t('العب مرة أخرى', 'Rejouer', 'Play again');
  String get backToMap => _t('العودة إلى الخريطة', 'Retour à la carte', 'Back to the map');
  // NEEDS NATIVE CHECK: "Review the lesson"
  String get reviewLesson => _t('راجع الدرس', 'Revoir la leçon', 'Review the lesson');
  // NEEDS NATIVE CHECK: "Send to the bot" (reactions)
  String get reactTitle => _t('ردّ على الروبوت', 'Réagis au bot', 'React to the bot');

  /// Reactions (fixed list, no free text). NEEDS NATIVE CHECK (all).
  List<String> get reactions => [
    // أحسنت = "well done"
    _t('👏 أحسنت', '👏 Bien joué', '👏 Well played'),
    // لعبة جميلة = "good game"
    _t('🤝 لعبة جميلة', '🤝 Belle partie', '🤝 Good game'),
    // مرة أخرى = "again"
    _t('🔥 مرة أخرى!', '🔥 Encore !', '🔥 Again!'),
    // تعلمت شيئًا = "I learnt something"
    _t('💡 تعلمت شيئًا', '💡 J’ai appris un truc', '💡 I learnt something'),
  ];

  // ------------------------------------------------------- Bot personality
  /// What the bot says before the game. [respectful] = Islamic studies,
  /// history (martyrs): neutral words only, no jokes. NEEDS NATIVE CHECK.
  String botHello(BotTier t, {required bool respectful}) {
    if (respectful) {
      // بالتوفيق = "good luck"
      return _t('بالتوفيق.', 'Bonne chance.', 'Good luck.');
    }
    return switch (t) {
      // "I am just starting too. Let's learn!"
      BotTier.rookie => _t('أنا أيضًا مبتدئ. لنتعلم معًا!', 'Je débute aussi. On apprend !', 'I am just starting too. Let’s learn!'),
      // "Ready? I am warmed up."
      BotTier.steady => _t('جاهز؟ أنا مستعد.', 'Prêt ? Moi aussi.', 'Ready? So am I.'),
      // "I trained a lot. Show me what you know!"
      BotTier.sharp => _t('تدرّبت كثيرًا. أرني ما تعرف!', 'Je me suis entraîné. Montre-moi !', 'I trained a lot. Show me what you know!'),
      // "Bac level. Take your time and think."
      BotTier.expert => _t('مستوى البكالوريا. خذ وقتك وفكّر.', 'Niveau bac. Prends ton temps.', 'Bac level. Take your time and think.'),
      // "I am the Bac Legend. Beat me and you are ready!"
      BotTier.legend => _t('أنا أسطورة البكالوريا. اهزمني وستكون جاهزًا!', 'Je suis la Légende du bac. Bats-moi !', 'I am the Bac Legend. Beat me and you are ready!'),
    };
  }

  /// After the game (never mocks: a loss is about practice). NEEDS NATIVE CHECK.
  String botAfter({required bool? studentWon, required bool respectful}) {
    if (respectful) {
      return switch (studentWon) {
        // "Well done."
        true => _t('أحسنت.', 'Bravo.', 'Well done.'),
        // "Good effort. Review the lesson and try again."
        _ => _t('جهد طيب. راجع الدرس وحاول مرة أخرى.', 'Bel effort. Revois la leçon et réessaie.', 'Good effort. Review the lesson and try again.'),
      };
    }
    return switch (studentWon) {
      // "Well played! You were faster than me."
      true => _t('أحسنت! كنت أفضل مني.', 'Bien joué ! Tu as été meilleur.', 'Well played! You did better than me.'),
      // "Equal! A rematch?"
      null => _t('تعادل! نعيد؟', 'Égalité ! Revanche ?', 'Equal! A rematch?'),
      // "Close one. Every try makes you stronger."
      false => _t('كانت قريبة. كل محاولة تقويك.', 'C’était serré. Chaque essai te rend plus fort.', 'Close one. Every try makes you stronger.'),
    };
  }

  // NEEDS NATIVE CHECK: "The bot answered" (shown when the labelled bot
  // has picked its answer; it is a program)
  String get botAnswered => _t('أجاب الروبوت', 'Le bot a répondu', 'Bot answered');
  // NEEDS NATIVE CHECK: "The bot is thinking…"
  String get botThinking => _t('الروبوت يفكّر…', 'Le bot réfléchit…', 'Bot is thinking…');
  // NEEDS NATIVE CHECK: "The bot's answer"
  String get botsPick => _t('جواب الروبوت', 'Réponse du bot', 'Bot’s answer');

  /// What the bot says during the game (short, friendly, never mocking).
  /// [respectful] = Islamic studies, history: neutral words, no jokes.
  /// NEEDS NATIVE CHECK (all).
  String botInGame(BotMoment m, {required bool respectful}) {
    if (respectful) {
      return switch (m) {
        // "Well done."
        BotMoment.streak || BotMoment.studentRight => _t('أحسنت.', 'Bravo.', 'Well done.'),
        // "Keep going."
        _ => _t('واصل.', 'Continue.', 'Keep going.'),
      };
    }
    return switch (m) {
      // "3 in a row! You are on fire."
      BotMoment.streak => _t('3 على التوالي! أنت في قمة تركيزك.', '3 d’affilée ! Tu es en feu.', '3 in a row! You are on fire.'),
      // "Nice one!"
      BotMoment.studentRight => _t('أحسنت!', 'Bien vu !', 'Nice one!'),
      // "Oops, I missed that one. Well done to you."
      BotMoment.botMissed => _t('أخطأت هذه! أحسنت أنت.', 'Oups, je me suis trompé ! Bien joué.', 'Oops, I missed that one! Well done.'),
      // "Tricky one for both of us. The solution helps."
      BotMoment.bothMissed => _t('سؤال صعب علينا معًا. الحل يساعدنا.', 'Dure pour nous deux. La solution aide.', 'Tricky for both of us. The solution helps.'),
      // "No problem, the next one is yours!"
      BotMoment.studentMissed => _t('لا بأس، السؤال القادم لك!', 'Pas grave, la prochaine est pour toi !', 'No problem, the next one is yours!'),
    };
  }

  /// The bot's fixed emoji reaction to a moment (a bot reaction, labelled).
  static String botEmoji(BotMoment m) => switch (m) {
    BotMoment.streak => '🔥',
    BotMoment.studentRight => '👏',
    BotMoment.botMissed => '😅',
    BotMoment.bothMissed => '🤔',
    BotMoment.studentMissed => '💪',
  };

  /// The bot's answer to a reaction (fixed). NEEDS NATIVE CHECK.
  String get botThanks => _t('شكرًا! 🤖', 'Merci ! 🤖', 'Thanks! 🤖');

  // ------------------------------------------------------------- Episodes
  // NEEDS NATIVE CHECK: "This episode"
  String get thisEpisode => _t('هذه الحلقة', 'Cet épisode', 'This episode');
  // NEEDS NATIVE CHECK: "Open the cards of this episode"
  String get openCards => _t('افتح بطاقات هذه الحلقة', 'Ouvre les cartes de cet épisode', 'Open the cards for this episode');
  // NEEDS NATIVE CHECK: "Play this episode" (5 questions)
  String get playEpisode => _t('العب هذه الحلقة', 'Joue cet épisode', 'Play this episode');
  // NEEDS NATIVE CHECK: "5 questions · stars on the map"
  String get playEpisodeSub => _t('5 أسئلة · نجوم على الخريطة', '5 questions · étoiles sur la carte', '5 questions · stars on the map');
  // NEEDS NATIVE CHECK: "N cards"
  String cards(int n) => _t('$n بطاقات', '$n cartes', '$n cards');
  // NEEDS NATIVE CHECK: تحقق من فهمك الآن = "check your understanding now"
  String get testYourself => _t('تحقق من فهمك الآن', 'Teste-toi maintenant', 'Test yourself now');
  // NEEDS NATIVE CHECK: "Tap to see the answer" (founder's words, build 15)
  String get tapToFlip => _t('المس لرؤية الإجابة', 'Touche pour voir la réponse', 'Tap to see the answer');
  // NEEDS NATIVE CHECK: "Card N of M"
  String cardOf(int n, int m) => _t('البطاقة $n من $m', 'Carte $n sur $m', 'Card $n of $m');
  // NEEDS NATIVE CHECK: "Done"
  String get done => _t('انتهيت', 'Terminé', 'Done');
  // NEEDS NATIVE CHECK: "This episode has no questions for a game yet."
  String get noEpisodeGame => _t(
    'لا توجد أسئلة كافية لهذه الحلقة بعد.',
    'Pas encore assez de questions pour cet épisode.',
    'This episode has no questions for a game yet.',
  );
  // NEEDS NATIVE CHECK: "No cards for this episode yet."
  String get noCards => _t('لا توجد بطاقات لهذه الحلقة بعد.', 'Pas encore de cartes pour cet épisode.', 'No cards for this episode yet.');

  // ----------------------------------------------------------------- Home
  // NEEDS NATIVE CHECK: "Continue" + "Subject · World 2 · Level 3"
  String get continuePlaying => _t('واصل اللعب', 'Continuer à jouer', 'Continue playing');
  // NEEDS NATIVE CHECK: "Continue" (Home slim row: "Continue: World 2 · Level 3")
  String get continueShort => _t('واصل', 'Continuer', 'Continue');
  // NEEDS NATIVE CHECK: "Tap to flip back" (back of a flash card)
  String get tapToFlipBack => _t('المس للرجوع إلى السؤال', 'Touche pour revenir à la question', 'Tap to flip back');
  // NEEDS NATIVE CHECK: "Answer" (label on the back of a flash card)
  String get answer => _t('الجواب', 'Réponse', 'Answer');

  // ------------------------------------------------------ Home spotlight
  // NEEDS NATIVE CHECK: "Play against the bot"
  String get spotPlayBot => _t('العب ضد الروبوت', 'Joue contre le bot', 'Play against the bot');
  // NEEDS NATIVE CHECK: "A level that fits you. It is a program, not a person."
  String get spotPlayBotLine => _t(
    'مستوى يناسبك. إنه برنامج وليس شخصًا.',
    'Un niveau fait pour toi. C’est un programme, pas une personne.',
    'A level that fits you. It is a program, not a person.',
  );
  // NEEDS NATIVE CHECK: "New world open"
  String get spotNewWorld => _t('عالم جديد مفتوح', 'Nouveau monde ouvert', 'New world open');
  // NEEDS NATIVE CHECK: "10 levels from your lessons"
  String get spotNewWorldLine => _t('10 مستويات من دروسك', '10 niveaux tirés de tes leçons', '10 levels from your lessons');
  // NEEDS NATIVE CHECK: ليلة البكالوريا = "Bac Night" (Thursday)
  String get spotBacNight => _t('ليلة البكالوريا', 'Nuit du bac', 'Bac Night');
  // NEEDS NATIVE CHECK: "Tonight at 20:30"
  String spotTonightAt(String hhmm) => _t('الليلة على الساعة $hhmm', 'Ce soir à $hhmm', 'Tonight at $hhmm');
  // NEEDS NATIVE CHECK: "Open" (the waiting room)
  String get spotOpenLobby => _t('افتح', 'Ouvrir', 'Open');
  // NEEDS NATIVE CHECK: "Same questions: who understands more?"
  String get spotDuelHeadline => _t('نفس الأسئلة، من يفهم أكثر؟', 'Mêmes questions : qui comprend le mieux ?', 'Same questions: who understands more?');
  // NEEDS NATIVE CHECK: "Send a link to a friend"
  String get spotDuelLine => _t('أرسل رابطًا لصديقك', 'Envoie un lien à un ami', 'Send a link to a friend');
  // NEEDS NATIVE CHECK: "Challenge"
  String get spotDuelButton => _t('تحدَّ', 'Défier', 'Challenge');
}
