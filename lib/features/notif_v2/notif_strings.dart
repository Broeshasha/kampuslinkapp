import 'package:flutter/widgets.dart';

/// Notifications V2 texts (settings screen, permission + battery sheets,
/// in-app banner). ALL Arabic and French lines: NEEDS NATIVE CHECK.
/// Kind wording for minors: no guilt, no pressure.
class NotifStrings {
  const NotifStrings(this.lang);

  final String lang;

  static NotifStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return NotifStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ------------------------------------------------ settings screen
  String get title => _t('الإشعارات', 'Notifications', 'Notifications');
  String get tileSub => _t('اختر ما يصلك', 'Choisis ce que tu reçois', 'Choose what you get');
  String switchTitle(String key) => switch (key) {
    'study' => _t('تذكير المراجعة', "Rappels d'étude", 'Study reminders'),
    'channels' => _t('أسئلة القنوات', 'Questions des chaînes', 'Channel questions'),
    'nb' => _t('سهرة المنافسة', 'Night Battle', 'Night Battle'),
    'challenges' => _t('نتائج التحديات', 'Résultats des défis', 'Challenge results'),
    _ => _t('إعلانات فهمت', 'Annonces de Fhemt', 'News from Fhemt'),
  };
  String switchSub(String key) => switch (key) {
    'study' => _t('تذكير واحد في اليوم على الأكثر', 'Un rappel par jour au maximum', 'At most one a day'),
    'channels' => _t('جديد القنوات التي انضممت إليها', 'Les nouveautés de tes chaînes', 'News from the channels you joined'),
    'nb' => _t('فقط في الليالي التي طلبت التذكير فيها', 'Seulement les soirs où tu as demandé un rappel', 'Only on nights you asked to be reminded'),
    'challenges' => _t('عندما يُنهي صديق تحديك', 'Quand un ami termine ton défi', 'When a friend finishes your challenge'),
    _ => _t('أخبار مهمة من فريق فهمت', "Les nouvelles importantes de l'équipe Fhemt", 'Important news from the Fhemt team'),
  };
  String get pauseWeek => _t('إيقاف الكل لمدة أسبوع', 'Tout mettre en pause 1 semaine', 'Pause all for 1 week');
  String pausedUntil(String date) => _t('متوقفة حتى $date', "En pause jusqu'au $date", 'Paused until $date');
  String get studyTime => _t('وقت المراجعة', "Heure d'étude", 'Study time');
  String get studyTimeAuto => _t('تلقائي (حسب عادتك)', 'Automatique (selon tes habitudes)', 'Automatic (from your habits)');
  String get studyTimeReset => _t('تلقائي', 'Automatique', 'Automatic');
  String get waiting => _t('سيُحفظ عند عودة الاتصال', 'Sera enregistré au retour de la connexion', 'Will be saved when you are back online');
  String get phoneOff => _t('الإشعارات متوقفة في إعدادات الهاتف', 'Notifications coupées dans les réglages du téléphone', 'Notifications are off in phone settings');
  String get channelOff => _t('متوقف في إعدادات الهاتف', 'Coupé dans les réglages du téléphone', 'Off in phone settings');
  String get openSettings => _t('الإعدادات', 'Réglages', 'Settings');

  // ------------------------------------------------ permission sheet
  String get askTitle => _t('هل نرسل لك إشعارًا؟', 'On te prévient ?', 'Shall we notify you?');
  String askWhy(String reason) => switch (reason) {
    'nb' => _t('لنذكّرك قبل بداية سهرة المنافسة.', 'Pour te rappeler le Night Battle avant le début.', 'To remind you before the Night Battle starts.'),
    'study' => _t('لنذكّرك بالمراجعة في الوقت الذي اخترته.', "Pour te rappeler d'étudier à l'heure choisie.", 'To remind you to study at the time you chose.'),
    'channel' => _t('لتعرف عندما ينشر سؤال جديد في القناة.', 'Pour savoir quand une nouvelle question arrive dans la chaîne.', 'To know when a new question arrives in the channel.'),
    _ => _t('لتعرف عندما يُنهي صديقك التحدي.', 'Pour savoir quand ton ami termine le défi.', 'To know when your friend finishes the challenge.'),
  };
  String get askAgain => _t(
    'الإشعارات متوقفة. يمكنك تشغيلها الآن، ويمكنك إيقاف أي نوع منها لاحقًا.',
    'Les notifications sont coupées. Tu peux les activer, et couper chaque type plus tard.',
    'Notifications are off. You can turn them on, and turn off any kind later.',
  );
  String get allow => _t('موافق', 'Autoriser', 'Allow');
  String get notNow => _t('ليس الآن', 'Pas maintenant', 'Not now');
  String get refused => _t(
    'الإشعارات متوقفة لتطبيق فهمت. يمكنك تشغيلها من الإعدادات.',
    'Les notifications de Fhemt sont coupées. Tu peux les activer dans les réglages.',
    'Notifications are off for Fhemt. You can turn them on in Settings.',
  );

  // ------------------------------------------------ happy-moment sheets + Home card (24 Dec 2026)
  // TODO(native-check): every Arabic line of this block
  String tomorrowAsk(String time) => _t(
    'هل تريد تذكيرًا غدًا على الساعة $time؟',
    'Tu veux un rappel demain à $time ?',
    'Want a reminder tomorrow at $time?',
  );
  String get yes => _t('نعم', 'Oui', 'Yes');
  String get offCardTitle => _t('فعّل التذكيرات', 'Active les rappels', 'Turn on reminders');
  String get offCardSub => _t(
    'الإشعارات متوقفة في إعدادات هاتفك.',
    'Les notifications sont coupées sur ton téléphone.',
    'Notifications are off on your phone.',
  );
  String get telegramAsk => _t(
    'انضم إلى قناة فهمت على تيليغرام',
    'Rejoins la chaîne Fhemt sur Telegram',
    'Join the Fhemt channel on Telegram',
  );
  String get join => _t('انضم', 'Rejoindre', 'Join');

  // ------------------------------------------------ battery help (once)
  String get batteryTitle => _t('لكي تصلك الإشعارات', 'Pour recevoir les notifications', 'So notifications reach you');
  String get batteryIntro => _t(
    'بعض الهواتف توقف التطبيقات المغلقة لتوفير البطارية. خطوتان بسيطتان:',
    "Certains téléphones arrêtent les applis fermées pour économiser la batterie. Deux étapes simples :",
    'Some phones stop closed apps to save battery. Two simple steps:',
  );
  String get batteryStep1 => _t(
    '1. افتح الإعدادات ثم «البطارية» واختر «بدون قيود».',
    '1. Ouvre les réglages, puis « Batterie », et choisis « Aucune restriction ».',
    '1. Open Settings, then "Battery", and choose "No restrictions".',
  );
  String get batteryStep2 => _t(
    '2. شغّل «التشغيل التلقائي» لتطبيق فهمت إن وُجد.',
    '2. Active « Démarrage automatique » pour Fhemt si tu le vois.',
    '2. Turn on "Auto-start" for Fhemt if you see it.',
  );
  String get later => _t('لاحقًا', 'Plus tard', 'Later');

  // ------------------------------------------------ banner
  String get open => _t('افتح', 'Ouvrir', 'Open');
}
