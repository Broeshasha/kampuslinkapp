import 'package:flutter/widgets.dart';

import '../../data/profile/live_division.dart';

/// Texts of the real Me tab (Phase 2). ar / fr / en like FhemtStrings,
/// kept apart so other screens' strings files are not touched. Every
/// Arabic line has its meaning in English.
class MeStrings {
  const MeStrings(this.lang);

  final String lang;

  static MeStrings of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ar';
    return MeStrings(const ['ar', 'fr', 'en'].contains(code) ? code : 'en');
  }

  String _t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };

  // NEEDS NATIVE CHECK: division names (founder 5 Dec: exactly these 5)
  String division(Division d) => switch (d) {
    Division.bronze => _t('البرونزي', 'Bronze', 'Bronze'),
    Division.silver => _t('الفضي', 'Argent', 'Silver'),
    Division.gold => _t('الذهبي', 'Or', 'Gold'),
    Division.diamond => _t('الماسي', 'Diamant', 'Diamond'),
    Division.legend => _t('أسطورة البكالوريا', 'Légende du bac', 'Bac Legend'),
  };

  // NEEDS NATIVE CHECK: "Division" (the league level)
  String get divisionTitle => _t('الدرجة', 'Division', 'Division');

  // NEEDS NATIVE CHECK: "Play a Night Battle to get your division"
  String get divisionNone => _t(
    'العب «سهرة المنافسة» لتحصل على درجتك',
    'Joue une Night Battle pour avoir ta division',
    'Play a Night Battle to get your division',
  );

  // NEEDS NATIVE CHECK: "Updated every week after the Night Battles"
  String get divisionHint => _t(
    'تتحدّث كل أسبوع بعد «سهرة المنافسة»',
    'Mise à jour chaque semaine après les Night Battles',
    'Updated every week after the Night Battles',
  );

  // NEEDS NATIVE CHECK: "My library" (saved cards + downloads)
  String get library => _t('مكتبتي', 'Ma bibliothèque', 'My library');

  // NEEDS NATIVE CHECK: "Account"
  String get account => _t('الحساب', 'Compte', 'Account');

  // NEEDS NATIVE CHECK: "App"
  String get app => _t('التطبيق', 'Application', 'App');

  // NEEDS NATIVE CHECK: "Help and info"
  String get help =>
      _t('المساعدة والمعلومات', 'Aide et infos', 'Help and info');

  // NEEDS NATIVE CHECK: "Report a problem"
  String get reportProblem =>
      _t('الإبلاغ عن مشكلة', 'Signaler un problème', 'Report a problem');

  // "Founder tools" (only the founder's account sees it; English is fine)
  String get founderTools =>
      _t('أدوات المؤسس', 'Outils fondateur', 'Founder tools');

  // NEEDS NATIVE CHECK: "Your avatar is only on this phone"
  String get avatarLocal => _t(
    'صورتك الرمزية على هذا الهاتف فقط',
    'Ton avatar reste sur ce téléphone',
    'Your avatar stays on this phone',
  );

  // NEEDS NATIVE CHECK: "Readiness per subject" (bac journey bars)
  String get readiness => _t(
    'الجاهزية في كل مادة',
    'Préparation par matière',
    'Readiness per subject',
  );

  // NEEDS NATIVE CHECK: "N weeks to the bac" (date not confirmed yet)
  String weeksToBac(int n) => _t(
    'حوالي $n أسبوع على البكالوريا',
    'Environ $n semaines avant le bac',
    'About $n weeks to the bac',
  );

  // NEEDS NATIVE CHECK: "N days to the bac"
  String daysToBac(int n) => _t(
    '$n يومًا على البكالوريا',
    '$n jours avant le bac',
    '$n days to the bac',
  );

  // NEEDS NATIVE CHECK: "Light mode for older phones"
  String get liteTitle => _t(
    'الوضع الخفيف للهواتف القديمة',
    'Mode léger pour anciens téléphones',
    'Light mode for older phones',
  );

  // NEEDS NATIVE CHECK: "Fewer effects, smoother on a weak phone"
  String get liteHint => _t(
    'مؤثرات أقل، وسلاسة أكبر على الهاتف الضعيف',
    'Moins d’effets, plus fluide sur un petit téléphone',
    'Fewer effects, smoother on a weak phone',
  );

  // NEEDS NATIVE CHECK: "Auto" / "On" / "Off"
  String get liteAuto => _t('تلقائي', 'Auto', 'Auto');
  String get liteOn => _t('مفعّل', 'Activé', 'On');
  String get liteOff => _t('متوقف', 'Désactivé', 'Off');
}
