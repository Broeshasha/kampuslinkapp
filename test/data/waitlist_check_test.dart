import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/profile/offers.dart';
import 'package:kampuslink/data/profile/waitlist_check.dart';

void main() {
  final offers = OnboardingOffers.fromMap({
    'specialities': [
      {
        'id': 5,
        'name': 'Architecture',
        'levels': [
          {
            'year': 'L1',
            'position': 1,
            'semesters': [1, 2],
            'label': {},
          },
        ],
      },
    ],
    'bac': {
      'streams': [
        {'code': 'GE', 'id': 80, 'name': 'GE', 'active': true},
        {'code': 'LP', 'id': 81, 'name': 'LP', 'active': false},
      ],
      'years': [
        {'year': '3AS', 'position': 1},
      ],
    },
  });

  test('waitlisted bac stream now open', () {
    const ge = WaitlistEntry(specialityId: 80, year: '3AS', name: 'GE');
    const lp = WaitlistEntry(specialityId: 81, year: '3AS', name: 'LP');
    expect(waitlistNowOffered(offers, ge), isTrue);
    expect(waitlistNowOffered(offers, lp), isFalse);
    expect(waitlistNowOffered(offers, null), isFalse);
  });

  test('university = frozen: a university waitlist is never announced', () {
    const l1 = WaitlistEntry(specialityId: 5, year: 'L1', name: 'Architecture');
    const anyYear = WaitlistEntry(specialityId: 5, name: 'Architecture');
    const typed = WaitlistEntry(specialityText: 'Geology', name: 'Geology');
    expect(waitlistNowOffered(offers, l1), isFalse);
    expect(waitlistNowOffered(offers, anyYear), isFalse);
    expect(waitlistNowOffered(offers, typed), isFalse);
  });

  test('the notification names the speciality in 3 languages', () {
    for (final lang in const ['fr', 'en', 'ar', 'xx']) {
      final t = waitlistTexts(lang, 'Architecture');
      expect(t.title, contains('Architecture'));
      expect(t.body, isNotEmpty);
    }
  });
}
