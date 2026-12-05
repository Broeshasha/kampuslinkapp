import 'package:flutter/widgets.dart';

/// Texts of the exact-time reminders (settings rows + notification texts).
/// Same pattern as fhemt_strings.dart: `_t(Arabic, French, English)`; the
/// English is the meaning of the Arabic.
/// - ALL Arabic here: NEEDS NATIVE CHECK (simple Fusha, Western digits).
/// - Kind texts only: no guilt, no pressure, no fake urgency.
/// Works without a BuildContext too (background isolates): ReminderStrings(lang).
class ReminderStrings {
  const ReminderStrings(this.lang);

  /// 'ar', 'fr' or 'en'.
  final String lang;

  static ReminderStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return ReminderStrings(
      const ['ar', 'fr', 'en'].contains(code) ? code : 'en',
    );
  }

  /// Any language code -> one of ours (French when unknown, like the app).
  static ReminderStrings forCode(String? code) =>
      ReminderStrings(const ['ar', 'fr', 'en'].contains(code) ? code! : 'fr');

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // ------------------------------------------------- exact-time ask (once)
  // NEEDS NATIVE CHECK. "Reminder on time?"
  String get exactAskTitle => _t(
    'تذكير في الوقت بالضبط؟',
    "Rappel à l'heure pile ?",
    'Reminder on time?',
  );

  // NEEDS NATIVE CHECK. "Allow exact reminders so the reminder arrives exactly at
  // [time]. Without it, it may arrive a few minutes late."
  String exactAskBody(String time) => _t(
    'اسمح بالتذكيرات الدقيقة ليصلك التذكير على الساعة $time بالضبط. بدونها قد يتأخر بضع دقائق.',
    'Autorise les rappels exacts pour recevoir le rappel à $time pile. Sinon, il peut arriver quelques minutes en retard.',
    'Allow exact reminders so the reminder arrives exactly at $time. Without it, it may arrive a few minutes late.',
  );

  // NEEDS NATIVE CHECK. "Not now"
  String get exactAskLater => _t('ليس الآن', 'Pas maintenant', 'Not now');

  // ------------------------------------ "Allow Fhemt to remind you" (once)
  // Shown once, in context, when the phone may hold the reminder (battery
  // saver) and / or refuses exact alarms.
  // NEEDS NATIVE CHECK. "Allow Fhemt to remind you"
  String get readyTitle => _t(
    'اسمح لفهمت بتذكيرك',
    'Autorise Fhemt à te rappeler',
    'Allow Fhemt to remind you',
  );

  // NEEDS NATIVE CHECK. "This phone may stop the reminder of [time] when
  // the app is closed."
  String readyBody(String time) => _t(
    'قد يوقف هذا الهاتف تذكير الساعة $time عندما يكون التطبيق مغلقًا.',
    'Ce téléphone peut bloquer le rappel de $time quand l\'appli est fermée.',
    'This phone may block the $time reminder when the app is closed.',
  );

  // NEEDS NATIVE CHECK. "Battery: no restrictions"
  String get allowBattery => _t(
    'البطارية: بدون قيود',
    'Batterie : sans restriction',
    'Battery: no restrictions',
  );

  // NEEDS NATIVE CHECK. "In the app settings, open Battery and choose
  // «No restrictions» (or «Unrestricted»)."
  String get batteryHint => _t(
    'في إعدادات التطبيق، افتح «البطارية» واختر «بدون قيود».',
    'Dans les paramètres de l\'appli, ouvre « Batterie » et choisis « Sans restriction ».',
    'In the app settings, open Battery and choose "Unrestricted".',
  );

  // NEEDS NATIVE CHECK. "On this phone, also turn on «Auto-start» for the
  // app (Settings or Phone Master)."
  String get autoStartHint => _t(
    'على هذا الهاتف، فعّل أيضًا «التشغيل التلقائي» للتطبيق (الإعدادات أو Phone Master).',
    'Sur ce téléphone, active aussi « Démarrage auto » pour l\'appli (Paramètres ou Phone Master).',
    'On this phone, also turn on "Auto-start" for the app (Settings or Phone Master).',
  );

  // ------------------------------------------------------------- Settings
  // NEEDS NATIVE CHECK. "On time, only if today's challenge is not done yet"
  String get daily5Exact => _t(
    'في وقتك بالضبط، فقط إذا لم تُنهِ تحدي اليوم بعد',
    'À l\'heure pile, seulement si le défi du jour n\'est pas fait',
    'On time, only if today\'s challenge is not done yet',
  );

  // NEEDS NATIVE CHECK. "Night Battle reminder"
  String get nbReminder =>
      _t('تذكير سهرة المنافسة', 'Rappel Night Battle', 'Night Battle reminder');

  // NEEDS NATIVE CHECK. "At 20:20, on nights with a game"
  String nbReminderSub(String time) => _t(
    'على الساعة $time، في الليالي التي فيها منافسة',
    'À $time, les soirs de partie',
    'At $time, on nights with a game',
  );

  // NEEDS NATIVE CHECK. "Messages from Fhemt" (server reminders)
  String get serverNudges =>
      _t('رسائل من فهمت', 'Messages de Fhemt', 'Messages from Fhemt');

  // NEEDS NATIVE CHECK. "At most one a day, when you forget"
  String get serverNudgesSub => _t(
    'رسالة واحدة في اليوم على الأكثر، إذا نسيت',
    'Un message par jour au plus, si tu oublies',
    'At most one a day, if you forget',
  );

  // NEEDS NATIVE CHECK. "Never at night, during school hours or at Maghrib."
  String get quietNote => _t(
    'لا تذكير في الليل ولا في أوقات الدراسة ولا عند المغرب.',
    'Jamais la nuit, pendant les cours ou au Maghrib.',
    'Never at night, during school hours or at Maghrib.',
  );

  // NEEDS NATIVE CHECK. "This phone may deliver reminders a few minutes late."
  String get inexactNote => _t(
    'قد يصل التذكير متأخرًا ببضع دقائق على هذا الهاتف.',
    'Sur ce téléphone, le rappel peut arriver quelques minutes en retard.',
    'On this phone, reminders may come a few minutes late.',
  );

  // NEEDS NATIVE CHECK. "Allow exact time"
  String get allowExact => _t(
    'السماح بالوقت الدقيق',
    'Autoriser l\'heure exacte',
    'Allow exact time',
  );

  // ------------------------------------------------------- Notifications
  // NEEDS NATIVE CHECK. Android channel name: "Night Battle"
  String get nbChannel => _t('سهرة المنافسة', 'Night Battle', 'Night Battle');

  // NEEDS NATIVE CHECK. "Reminder 10 minutes before the Night Battle"
  String get nbChannelDescription => _t(
    'تذكير قبل بداية سهرة المنافسة',
    'Rappel avant le début du Night Battle',
    'Reminder before the Night Battle starts',
  );

  // NEEDS NATIVE CHECK. "Night Battle at 20:30"
  String nbTitle(String time) => _t(
    'سهرة المنافسة على الساعة $time',
    'Night Battle à $time',
    'Night Battle at $time',
  );

  // NEEDS NATIVE CHECK. "It starts soon. Join if you feel like it."
  String get nbBody => _t(
    'تبدأ بعد قليل. انضمّ إن أردت.',
    'Ça commence bientôt. Rejoins-nous si tu veux.',
    'It starts soon. Join if you feel like it.',
  );

  // NEEDS NATIVE CHECK. "It starts soon. Today's challenge is waiting for
  // you too, whenever you like."
  String get nbBodyWithDaily5 => _t(
    'تبدأ بعد قليل. وتحدي اليوم ينتظرك أيضًا متى شئت.',
    'Ça commence bientôt. Le défi du jour t\'attend aussi, quand tu veux.',
    'It starts soon. Today\'s challenge is waiting too, whenever you like.',
  );
}
