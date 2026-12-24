import 'package:flutter/widgets.dart';

/// Texts of Study Buddy (docs/claude/HANDOVER_SOCIAL.md). ar / fr / en.
/// Kind words only: never blame, fear or a countdown.
class BuddyStrings {
  const BuddyStrings(this.lang);

  final String lang;

  static BuddyStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return BuddyStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  /// A username inside a right-to-left sentence keeps its own order.
  static String nick(String n) => '\u2068$n\u2069';

  // ------------------------------------------------------------ names
  // TODO(native-check): "Study buddy"
  String get title => _t('رفيق الدراسة', 'Study buddy', 'Study buddy');
  // TODO(native-check): "Study buddies"
  String get titlePlural => _t('رفقاء الدراسة', 'Study buddies', 'Study buddies');
  // TODO(native-check): "3 at most"
  String get max3 => _t('3 على الأكثر', '3 au maximum', '3 at most');
  // TODO(native-check): "Add a friend"
  String get addFriend => _t('أضف صديقًا', 'Ajouter un ami', 'Add a friend');

  /// The stream alone, never a wilaya or a school. null = unknown.
  // TODO(native-check): the names of the bac streams
  String? stream(String? s) => switch (s) {
    'se' => _t('علوم تجريبية', 'Sciences exp.', 'Experimental sciences'),
    'm' => _t('رياضيات', 'Mathématiques', 'Mathematics'),
    'mtm' || 'tm' => _t('تقني رياضي', 'Techniques mathématiques', 'Technical mathematics'),
    'ge' => _t('تسيير واقتصاد', 'Gestion et économie', 'Management and economics'),
    'lp' => _t('آداب وفلسفة', 'Lettres et philosophie', 'Letters and philosophy'),
    'le' => _t('لغات أجنبية', 'Langues étrangères', 'Foreign languages'),
    _ => null,
  };
  // TODO(native-check): "Bac class of 2027"
  String get promo => _t('دفعة بكالوريا 2027', 'Promo bac 2027', 'Bac class of 2027');

  // ------------------------------------------------------------ card
  // TODO(native-check): "14 days with sara"
  String daysWith(int n, String name) => _t(
    n == 1
        ? 'يوم واحد مع ${nick(name)}'
        : n == 2
        ? 'يومان مع ${nick(name)}'
        : n >= 3 && n <= 10
        ? 'أيام مع ${nick(name)}'
        : 'يومًا مع ${nick(name)}',
    '${n <= 1 ? 'jour' : 'jours'} avec ${nick(name)}',
    '${n == 1 ? 'day' : 'days'} with ${nick(name)}',
  );
  // TODO(native-check): "days together with" (under the big number)
  String together(int n) => _t(
    n == 1
        ? 'يوم معًا، أنت و'
        : n == 2
        ? 'يومان معًا، أنت و'
        : n >= 3 && n <= 10
        ? 'أيام معًا، أنت و'
        : 'يومًا معًا، أنت و',
    '${n <= 1 ? 'jour' : 'jours'} ensemble avec ',
    '${n == 1 ? 'day' : 'days'} together with ',
  );
  // TODO(native-check): "You: done today · sara: not yet today"
  String todayLine({required bool me, required bool buddy, required String name}) {
    final n = nick(name);
    if (me && buddy) return bothToday;
    final you = _t(me ? 'أنت ✓' : 'أنت: ليس بعد', me ? 'Toi ✓' : 'Toi : pas encore', me ? 'You ✓' : 'You: not yet');
    final other = buddy
        ? '$n ✓'
        : _t('$n: ليس بعد اليوم', "$n : pas encore aujourd'hui", '$n: not yet today');
    return '$you · $other';
  }

  // TODO(native-check): "You both studied today. Flame kept!"
  String get bothToday => _t(
    'درستما معًا اليوم. الشعلة محفوظة!',
    'Vous avez étudié tous les deux. Flamme gardée !',
    'You both studied. Flame kept!',
  );
  // TODO(native-check): "Your flame starts tomorrow"
  String get startsTomorrow =>
      _t('شعلتكما تبدأ غدًا', 'Votre flamme commence demain', 'Your flame starts tomorrow');
  // TODO(native-check): "A new flame to light"
  String get newFlame => _t('شعلة جديدة لإشعالها', 'Nouvelle flamme à allumer', 'A new flame to light');
  // TODO(native-check): "We are still counting yesterday"
  String get checking =>
      _t('ما زلنا نحسب يوم أمس', 'On compte encore la journée d’hier', 'We are still counting yesterday');
  // TODO(native-check): "Studied today" / "Not yet today"
  String studiedStatus(bool yes) => yes
      ? _t('درس اليوم', "A étudié aujourd'hui", 'Studied today')
      : _t('ليس بعد اليوم', "Pas encore aujourd'hui", 'Not yet today');
  // TODO(native-check): "Cheer on"
  String get cheer => _t('شجّع', 'Encourager', 'Cheer on');
  // TODO(native-check): "Cheer on sara"
  String cheerName(String n) =>
      _t('شجّع ${nick(n)}', 'Encourager ${nick(n)}', 'Cheer on ${nick(n)}');
  // TODO(native-check): "Cheer sent"
  String get cheered => _t('تم إرسال التشجيع', 'Encouragement envoyé', 'Cheer sent');
  // TODO(native-check): "Study with a friend"
  String get inviteTitle => _t('ادرس مع صديق', 'Étudie avec un ami', 'Study with a friend');
  // TODO(native-check): "One common flame, no chat"
  String get inviteCardLine =>
      _t('شعلة مشتركة، دون دردشة', 'Une flamme commune, pas de chat', 'One common flame, no chat');
  // TODO(native-check): "Hide"
  String get hide => _t('إخفاء', 'Masquer', 'Hide');

  // ------------------------------------------------------------ page
  // TODO(native-check): "1 rest day a week · you still have 1" / "used this week"
  String restLine(bool used) => used
      ? _t(
          'يوم راحة واحد في الأسبوع · استُعمل هذا الأسبوع',
          '1 jour de repos par semaine · déjà utilisé',
          '1 rest day a week · used this week',
        )
      : _t(
          'يوم راحة واحد في الأسبوع · بقي لكما 1',
          '1 jour de repos par semaine · il vous en reste 1',
          '1 rest day a week · 1 left',
        );
  // TODO(native-check): "Record: 21 days"
  String record(int n) => _t('الرقم القياسي: $n', 'Record : $n j', 'Record: $n d');
  // TODO(native-check): "This week"
  String get thisWeek => _t('هذا الأسبوع', 'Cette semaine', 'This week');
  // TODO(native-check): the colours of the week
  String get weekLegend => _t(
    'برتقالي = درستما معًا. رمادي = واحد فقط. أزرق = يوم راحة.',
    'Orange = vous deux avez étudié. Gris = un seul. Bleu = jour de repos.',
    'Orange = both studied. Grey = only one. Blue = rest day.',
  );
  // TODO(native-check): one day of the week, for a screen reader
  String weekDay(String code) => switch (code) {
    'both' => _t('درستما معًا', 'vous deux', 'both studied'),
    'one' => _t('واحد فقط', 'un seul', 'only one'),
    'none' => _t('لا أحد', 'personne', 'nobody'),
    'rest' => _t('يوم راحة', 'jour de repos', 'rest day'),
    'pause' => _t('توقف', 'pause', 'pause'),
    'today' => today,
    _ => '',
  };
  // TODO(native-check): "Today"
  String get today => _t('اليوم', "Aujourd'hui", 'Today');
  // TODO(native-check): "Nothing to do, well done"
  String get allDone => _t('لا شيء لفعله، أحسنتما', 'Rien à faire, bravo', 'Nothing to do, well done');
  // TODO(native-check): "Do my Daily 5"
  String get doDaily5 => _t('أنجز تحدي اليوم', 'Faire mon Daily 5', 'Do my Daily 5');
  // TODO(native-check): "1 cheer a day · no pressure"
  String get cheerHint => _t(
    'تشجيع واحد في اليوم · دون ضغط',
    "1 encouragement par jour · « Ton buddy t'attend », sans pression",
    '1 cheer a day · "Your buddy is waiting for you", no pressure',
  );
  // TODO(native-check): "Study first, then cheer your buddy on"
  String get studyFirst => _t(
    'ادرس أولًا، ثم شجّع رفيقك',
    'Étudie d’abord, puis encourage ton buddy',
    'Study first, then cheer your buddy on',
  );
  // TODO(native-check): "Leave this buddy"
  String get leave => _t('إنهاء هذه الرفقة', 'Quitter ce buddy', 'Leave this buddy');
  // TODO(native-check): "Stop the common flame with sara?"
  String leaveAsk(String n) => _t(
    'إيقاف الشعلة المشتركة مع ${nick(n)}؟',
    'Arrêter la flamme commune avec ${nick(n)} ?',
    'Stop the common flame with ${nick(n)}?',
  );
  // TODO(native-check): "No message is sent. You can start again later with a new code."
  String get leaveBody => _t(
    'لن تُرسل أي رسالة. يمكنكما البدء من جديد لاحقًا برمز جديد.',
    'Aucun message n’est envoyé. Vous pourrez recommencer plus tard avec un nouveau code.',
    'No message is sent. You can start again later with a new code.',
  );
  // TODO(native-check): "Block"
  String get block => _t('حظر', 'Bloquer', 'Block');
  // TODO(native-check): "Block sara?"
  String blockAsk(String n) => _t('حظر ${nick(n)}؟', 'Bloquer ${nick(n)} ?', 'Block ${nick(n)}?');
  // TODO(native-check): "You will no longer see each other in the app. No message is sent."
  String get blockBody => _t(
    'لن يرى أحدكما الآخر في التطبيق بعد الآن. لن تُرسل أي رسالة.',
    'Vous ne vous verrez plus dans l’application. Aucun message n’est envoyé.',
    'You will no longer see each other in the app. No message is sent.',
  );
  // TODO(native-check): "Cancel"
  String get cancel => _t('إلغاء', 'Annuler', 'Cancel');
  // TODO(native-check): "More"
  String get more => _t('المزيد', 'Plus', 'More');
  // TODO(native-check): "No buddy yet"
  String get none => _t('لا يوجد رفيق بعد', 'Pas encore de buddy', 'No buddy yet');
  // TODO(native-check): "Available soon"
  String get notYet => _t('متاح قريبًا', 'Bientôt disponible', 'Available soon');
  // TODO(native-check): "Sign in with Google to study with a friend"
  String get needAccount => _t(
    'سجّل الدخول بحساب Google لتدرس مع صديق',
    'Connecte-toi avec Google pour étudier avec un ami',
    'Sign in with Google to study with a friend',
  );

  // ------------------------------------------------------------ invite
  // TODO(native-check): "You study the same day, your common flame grows. No chat."
  String get inviteBody => _t(
    'تدرسان في اليوم نفسه فتكبر شعلتكما المشتركة. دون دردشة.',
    'Vous étudiez le même jour, votre flamme commune grandit. Pas de chat.',
    'You study on the same day, your common flame grows. No chat.',
  );
  // TODO(native-check): "Your code"
  String get yourCode => _t('رمزك', 'Ton code', 'Your code');
  // TODO(native-check): "Valid 48 h · one friend only"
  String get codeValid =>
      _t('صالح 48 ساعة · لصديق واحد', 'Valable 48 h · un seul ami', 'Valid 48 h · one friend only');
  // TODO(native-check): "Create my code"
  String get makeCode => _t('أنشئ رمزي', 'Créer mon code', 'Create my code');
  // TODO(native-check): "Send the link"
  String get sendLink => _t('أرسل الرابط', 'Envoyer le lien', 'Send the link');
  // TODO(native-check): "I have a friend's code"
  String get haveCode => _t('لدي رمز من صديق', "J'ai le code d'un ami", "I have a friend's code");
  // TODO(native-check): "Your friend's code"
  String get friendCode => _t('رمز صديقك', 'Le code de ton ami', "Your friend's code");
  // TODO(native-check): "Continue"
  String get next => _t('متابعة', 'Continuer', 'Continue');
  // TODO(native-check): the shared text: "Study with me on Fhemt. My code: FH-..., valid 48 h."
  String shareText(String code) => _t(
    'ادرس معي على فهمت، لكل منا مراجعته وشعلتنا مشتركة. رمزي: $code (صالح 48 ساعة).',
    'Étudie avec moi sur Fhemt : chacun révise de son côté, notre flamme grandit. Mon code : $code (valable 48 h).',
    'Study with me on Fhemt: we each study, our flame grows. My code: $code (valid 48 h).',
  );

  // ------------------------------------------------------------ accept
  // TODO(native-check): "sara wants to be your study buddy"
  String wants(String n) => _t(
    '${nick(n)} يريد أن يكون رفيق دراستك',
    '${nick(n)} veut être ton study buddy',
    '${nick(n)} wants to be your study buddy',
  );
  // TODO(native-check): "How it works"
  String get how => _t('كيف يعمل', 'Comment ça marche', 'How it works');
  // TODO(native-check): the 3 rules
  List<String> get rules => [
    _t(
      'كل واحد يدرس وحده: تحدي اليوم أو درس أو مباراة تكفي.',
      'Chacun étudie de son côté : un Daily 5, une leçon ou un match suffit.',
      'You each study on your own: a Daily 5, a lesson or a match is enough.',
    ),
    _t(
      'إذا درستما في اليوم نفسه، تكبر شعلتكما المشتركة بيوم.',
      'Si vous étudiez tous les deux le même jour, votre flamme commune grandit de 1.',
      'If you both study on the same day, your common flame grows by 1.',
    ),
    _t(
      'يوم راحة واحد في الأسبوع يحفظ الشعلة إذا نسي أحدكما.',
      "Un jour de repos par semaine garde la flamme si l'un de vous oublie.",
      'One rest day a week keeps the flame if one of you forgets.',
    ),
  ];
  // TODO(native-check): what the other one sees: username, studied today yes / no, nothing else
  String sees(String n) => _t(
    'سيرى ${nick(n)} فقط اسمك المستعار وهل درست اليوم (نعم أو لا)، وأنت كذلك. لا ملاحظات ولا نتائج ولا دردشة.',
    "${nick(n)} verra seulement ton pseudo et si tu as étudié aujourd'hui (oui ou non), et toi pareil. Pas tes notes, pas tes scores, pas de chat.",
    '${nick(n)} will only see your username and whether you studied today (yes or no), and you the same. Not your notes, not your scores, no chat.',
  );
  // TODO(native-check): "Accept"
  String get accept => _t('قبول', 'Accepter', 'Accept');
  // TODO(native-check): "Not now"
  String get notNow => _t('ليس الآن', 'Pas maintenant', 'Not now');

  /// Why it did not work, in calm words.
  // TODO(native-check): every answer below
  String error(String code) => switch (code) {
    'offline' => _t('لا يوجد إنترنت. أعد المحاولة لاحقًا.', 'Pas de connexion. Réessaie plus tard.', 'No connection. Try again later.'),
    'bad_code' => _t(
      'هذا الرمز غير صالح أو انتهت مدته. اطلب رمزًا جديدًا من صديقك.',
      'Ce code n’est pas valable ou a expiré. Demande un nouveau code à ton ami.',
      'This code is not valid or has expired. Ask your friend for a new one.',
    ),
    'own_code' => _t('هذا رمزك أنت. أرسله إلى صديق.', 'C’est ton propre code. Envoie-le à un ami.', 'This is your own code. Send it to a friend.'),
    'already' => _t('أنتما رفيقان بالفعل.', 'Vous êtes déjà buddies.', 'You are already buddies.'),
    'full_me' => _t('لديك 3 رفقاء بالفعل.', 'Tu as déjà 3 buddies.', 'You already have 3 buddies.'),
    'full_them' => _t('لدى صديقك 3 رفقاء بالفعل.', 'Ton ami a déjà 3 buddies.', 'Your friend already has 3 buddies.'),
    'too_many_tries' => _t('محاولات كثيرة اليوم. أعد المحاولة غدًا.', 'Trop d’essais aujourd’hui. Réessaie demain.', 'Too many tries today. Try again tomorrow.'),
    'daily_limit' => _t('3 رموز في اليوم على الأكثر. عُد غدًا.', '3 codes par jour au maximum. Reviens demain.', '3 codes a day at most. Come back tomorrow.'),
    'study_first' => studyFirst,
    'already_studied' => bothToday,
    'already_nudged' => cheered,
    'guest' || 'no_username' || 'signed_out' => needAccount,
    'off' => notYet,
    _ => _t('حدث خطأ. أعد المحاولة.', 'Ça n’a pas marché. Réessaie.', 'That did not work. Try again.'),
  };

  // ------------------------------------------------------------ moments
  // TODO(native-check): "You both studied!"
  String get keptTitle => _t('درستما معًا!', 'Vous avez étudié tous les deux !', 'You both studied!');
  // TODO(native-check): "The flame with sara is now at 15 days. See you tomorrow."
  String keptBody(String n, int days) => _t(
    'شعلتك مع ${nick(n)} وصلت إلى $days.\nإلى الغد.',
    'La flamme avec ${nick(n)} passe à $days ${days <= 1 ? 'jour' : 'jours'}.\nÀ demain.',
    'Your flame with ${nick(n)} is now at $days ${days == 1 ? 'day' : 'days'}.\nSee you tomorrow.',
  );
  // TODO(native-check): "Great"
  String get great => _t('رائع', 'Super', 'Great');
  // TODO(native-check): "One week together" / "14 days together"
  String milestoneTitle(int n) => n == 7
      ? _t('أسبوع معًا', 'Une semaine ensemble', 'One week together')
      : _t('$n يومًا معًا', '$n jours ensemble', '$n days together');
  // TODO(native-check): "Your flame changes colour. Next colour at 14 days."
  String milestoneBody(int? next) =>
      _t('شعلتكما تغيّر لونها.', 'Votre flamme change de couleur.', 'Your flame changes colour.') +
      (next == null
          ? ''
          : '\n${_t('اللون التالي عند $next يومًا.', 'Prochaine couleur à $next jours.', 'Next colour at $next days.')}');
  // TODO(native-check): "See our flame"
  String get seeFlame => _t('شاهد شعلتنا', 'Voir notre flamme', 'See our flame');
  // TODO(native-check): "It happens. Study on the same day to light it again. Your record (21 days) stays."
  String brokenBody(int best) => _t(
    'هذا يحدث. ادرسا في اليوم نفسه لإشعالها من جديد. رقمكما القياسي ($best) باقٍ.',
    'Ça arrive. Étudiez tous les deux le même jour pour la rallumer. Votre record ($best j) reste.',
    'It happens. Both study on the same day to light it again. Your record ($best d) stays.',
  );

  // ------------------------------------------------------------ alerts
  // TODO(native-check): "Get your buddy's cheers?"
  String get askTitle => _t(
    'هل تريد استقبال تشجيع رفيقك؟',
    'Recevoir les encouragements de ton buddy ?',
    "Get your buddy's cheers?",
  );
  // TODO(native-check): "2 a day at most, never at night. You can change it in Notifications."
  String get askBody => _t(
    'إشعاران في اليوم على الأكثر، ولا شيء في الليل. يمكنك التغيير من الإشعارات.',
    '2 alertes par jour au maximum, jamais la nuit. Tu peux changer dans Notifications.',
    '2 alerts a day at most, never at night. You can change it in Notifications.',
  );
  // TODO(native-check): "Yes"
  String get yes => _t('نعم', 'Oui', 'Yes');
  // TODO(native-check): "No thanks"
  String get no => _t('لا، شكرًا', 'Non merci', 'No thanks');
  // TODO(native-check): "Friends" (title of the group of switches)
  String get alertsGroup => _t('الأصدقاء', 'Entre amis', 'Friends');
  // TODO(native-check): "These come on top of the 2 study reminders. Never at night."
  String get alertsNote => _t(
    'تُضاف إلى تذكيرات المراجعة. لا شيء بين 22:00 و08:00.',
    'En plus des rappels d’étude. Rien entre 22:00 et 08:00.',
    'On top of the study reminders. Nothing between 22:00 and 08:00.',
  );
  // TODO(native-check): the switches of the social alerts
  (String, String) alert(String key) => switch (key) {
    'buddy_nudge' => (
      _t('تشجيع رفيق الدراسة', 'Encouragements de mon buddy', "My buddy's cheers"),
      _t('تشجيع واحد في اليوم من كل رفيق', '1 par jour et par buddy au plus', '1 a day per buddy at most'),
    ),
    'buddy_reminder' => (
      _t('تذكير الرفيق مساءً', 'Rappel du soir avec mon buddy', 'Evening buddy reminder'),
      _t('حوالي 20:00، إذا درس رفيقك', 'Vers 20:00, si ton buddy a révisé', 'Around 20:00, if your buddy studied'),
    ),
    'desk_reactions' => (
      _t('التفاعلات على مكتبي', 'Réactions à mon bureau', 'Reactions to my desk'),
      _t('مجمّعة، مرة كل ساعتين على الأكثر', 'Groupées, 1 toutes les 2 h au plus', 'Grouped, 1 every 2 h at most'),
    ),
    'note_reactions' => (
      _t('التفاعلات على ملاحظاتي', 'Réactions à mes notes', 'Reactions to my notes'),
      _t('مجمّعة، مرة كل ساعتين على الأكثر', 'Groupées, 1 toutes les 2 h au plus', 'Grouped, 1 every 2 h at most'),
    ),
    _ => (
      _t('متابعون جدد', 'Nouveaux abonnés', 'New followers'),
      _t('مرة في اليوم على الأكثر، دون أسماء', '1 par jour au plus, sans noms', '1 a day at most, no names'),
    ),
  };
  // TODO(native-check): website: "Your friend invites you to study together" / "Get the app"
  String get webTitle => _t(
    'صديقك يدعوك للدراسة معًا',
    'Ton ami t’invite à étudier ensemble',
    'Your friend invites you to study together',
  );
  String get getApp => _t('نزّل التطبيق', 'Installer l’application', 'Get the app');
}
