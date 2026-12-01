// Gallery-only Me tab samples: guest new (short version), guest day 3,
// saved account day 10 (league + people unlocked). Badge names are samples
// (ar Fusha, NEEDS NATIVE CHECK; fr / en = meaning).

import 'package:flutter/material.dart';

import '../me/me_view.dart';
import '../tokens.dart';

String _t(String lang, String ar, String fr, String en) => switch (lang) {
  'ar' => ar,
  'fr' => fr,
  _ => en,
};

List<MeBadge> _badges(String lang, {required int earned}) {
  final all = [
    MeBadge(
      Icons.sports_esports_rounded,
      _t(lang, 'المباراة الأولى', 'Premier match', 'First match'),
      how: _t(
        lang,
        'العب مباراتك الأولى',
        'Joue ton premier match',
        'Play your first match',
      ),
    ),
    MeBadge(
      Icons.local_fire_department_rounded,
      _t(lang, '3 أيام متتالية', '3 jours de suite', '3 days in a row'),
      how: _t(
        lang,
        'ادرس 3 أيام متتالية',
        'Étudie 3 jours de suite',
        'Study 3 days in a row',
      ),
    ),
    MeBadge(
      Icons.bolt_rounded,
      _t(lang, '5 من 5', '5 sur 5', '5 out of 5'),
      how: _t(
        lang,
        'أجب عن الخمسة كلها صحيحة',
        'Réussis les 5 questions',
        'Get all 5 right',
      ),
    ),
    MeBadge(
      Icons.local_fire_department_rounded,
      _t(lang, '7 أيام متتالية', '7 jours de suite', '7 days in a row'),
      how: _t(
        lang,
        'ادرس 7 أيام متتالية',
        'Étudie 7 jours de suite',
        'Study 7 days in a row',
      ),
    ),
    MeBadge(
      Icons.workspace_premium_rounded,
      _t(lang, 'وحدة ذهبية', 'Chapitre en or', 'Gold chapter'),
      how: _t(
        lang,
        '80% في أسئلة وحدة',
        '80 % aux questions d\'un chapitre',
        '80% on a chapter',
      ),
    ),
    MeBadge(
      Icons.emoji_events_rounded,
      _t(lang, '66 يومًا', '66 jours', '66 days'),
      how: _t(
        lang,
        'تحدي 66 يومًا',
        'Le défi des 66 jours',
        'The 66-day challenge',
      ),
    ),
  ];
  return [
    for (var i = 0; i < all.length; i++)
      MeBadge(all[i].icon, all[i].name, earned: i < earned, how: all[i].how),
  ];
}

MeData mockMe(String lang, String variant) => switch (variant) {
  'guest-new' => const MeData(
    username: 'najm_427',
    avatar: 0,
    isGuest: true,
    streak: 1,
    freezes: 2,
    week: [false, false, false, false, false, false, true],
    minutesWeek: 6,
    answersWeek: 10,
    bestCombo: 3,
    dataToday: 1,
    dataMonth: 1,
  ),
  'guest-day3' => MeData(
    username: 'najm_427',
    avatar: 5,
    isGuest: true,
    streak: 3,
    freezes: 2,
    week: const [false, false, false, false, true, true, true],
    minutesWeek: 34,
    answersWeek: 41,
    bestCombo: 5,
    badges: _badges(lang, earned: 2),
    dataToday: 3,
    dataMonth: 9,
  ),
  _ => MeData(
    username: 'najm_427',
    avatar: 5,
    isGuest: false,
    streak: 10,
    freezes: 3,
    week: const [true, true, true, false, true, true, true],
    minutesWeek: 96,
    answersWeek: 128,
    bestCombo: 9,
    daysToBac: 182,
    fullProgress: true,
    subjects: [
      MeSubject(
        FSubject.svt,
        _t(lang, 'علوم الطبيعة والحياة', 'SVT', 'Natural & life sciences'),
        0.32,
        1,
        5,
      ),
      MeSubject(
        FSubject.physics,
        _t(lang, 'الفيزياء', 'Physique', 'Physics'),
        0.41,
        1,
        4,
      ),
      MeSubject(
        FSubject.chemistry,
        _t(lang, 'الكيمياء', 'Chimie', 'Chemistry'),
        0.18,
        0,
        3,
      ),
      MeSubject(
        FSubject.maths,
        _t(lang, 'الرياضيات', 'Mathématiques', 'Maths'),
        0.55,
        2,
        7,
      ),
    ],
    badges: _badges(lang, earned: 4),
    leagueUnlocked: true,
    leagueRank: 7,
    peopleUnlocked: true,
    friends: const [MeFriend('qalam_88', 3, 4), MeFriend('student_27', 8, 2)],
    groupName: _t(lang, 'سهارة 2027', 'Sahara 2027', 'Sahara 2027'),
    groupMembers: 6,
    dataToday: 12,
    dataMonth: 148,
  ),
};
