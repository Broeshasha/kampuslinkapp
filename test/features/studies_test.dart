import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/offers.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/features/onboarding/bac_form.dart';
import 'package:kampuslink/features/onboarding/onboarding_status.dart';
import 'package:kampuslink/features/onboarding/studies_step.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _level(String year, int position, List<int> semesters) => {
  'year': year,
  'position': position,
  'semesters': semesters,
  'label': {'en': year, 'fr': year, 'ar': year},
};

/// 2 offered specialities (Mining L2/L3 with semesters, Medicine unified
/// with no semesters) and one that is not offered yet. With [bac], the bac
/// streams too (production today).
Map<String, dynamic> _payload({bool bac = true}) => {
  'universities': [
    {'id': 1, 'name': 'Constantine 3'},
  ],
  'specialities': [
    {
      'id': 2,
      'name': 'Mining engineering',
      'year_system': 'lmd',
      'learn_enabled': true,
      'levels': [
        _level('L3', 2, [5, 6]),
        _level('L2', 1, [3, 4]),
      ],
    },
    {
      'id': 9,
      'name': 'Medicine',
      'year_system': 'unified',
      'learn_enabled': true,
      'levels': [_level('Y1', 1, [])],
    },
  ],
  'other_specialities': [
    {'id': 5, 'name': 'Architecture'},
  ],
  'waitlisted': false,
  if (bac)
    'bac': {
      'streams': [
        {'code': 'SE', 'id': 74, 'name': 'SE', 'active': true},
        {'code': 'M', 'id': 75, 'name': 'M', 'active': false},
      ],
      'years': [
        {'year': '3AS', 'position': 1},
      ],
    },
};

Future<AppDatabase> _pump(
  WidgetTester tester,
  Widget child, {
  Map<String, dynamic>? payload,
}) async {
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  SharedPreferences.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(p),
        appDatabaseProvider.overrideWithValue(db),
        onboardingOptionsProvider.overrideWith(
          (ref) async => payload ?? _payload(),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: child),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  return db;
}

Future<void> _end(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(db.close);
}

void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  test('offers: only offered specialities and years, sorted', () {
    final o = OnboardingOffers.fromMap(_payload());
    expect(o.specialities.map((s) => s.name), [
      'Mining engineering',
      'Medicine',
    ]);
    expect(o.speciality(2)!.levels.map((l) => l.year), ['L2', 'L3']);
    expect(o.speciality(9)!.levels.single.semesters, isEmpty);
    expect(o.offers(2, 'L3'), isTrue);
    expect(o.offers(2, 'M1'), isFalse);
    expect(o.offers(5, null), isFalse);
    expect(o.others.single.name, 'Architecture');
  });

  testWidgets(
    'university = frozen: a new student never sees the university choice',
    (tester) async {
      final db = await _pump(tester, StudiesStep(onDone: () {}));
      // straight to the bac form, even when the server still offers
      // university specialities
      expect(find.byType(BacForm), findsOneWidget);
      expect(find.text(en.trackQuestion), findsNothing);
      expect(find.text(en.trackUniversity), findsNothing);
      expect(find.text(en.universityLabel), findsNothing);
      expect(find.text('Mining engineering'), findsNothing);
      expect(find.text('Constantine 3'), findsNothing);
      await _end(tester, db);
    },
  );

  testWidgets(
    'no bac streams from the server: retry, never a university form',
    (tester) async {
      final db = await _pump(
        tester,
        StudiesStep(onDone: () {}),
        payload: _payload(bac: false),
      );
      expect(find.byType(BacForm), findsNothing);
      expect(find.text(en.retry), findsOneWidget);
      expect(find.text(en.universityLabel), findsNothing);
      expect(find.text(en.trackUniversity), findsNothing);
      await _end(tester, db);
    },
  );
}
