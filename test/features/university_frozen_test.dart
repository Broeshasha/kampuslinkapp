import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart' show modulesStreamProvider;
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:kampuslink/features/modules/modules_page.dart';
import 'package:kampuslink/features/profile/semester_sheet.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:kampuslink/ui/fhemt/fhemt_strings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// University = FROZEN (founder, Dec 2026).

class _Sync extends SyncController {
  @override
  SyncState build() => const SyncState();
}

class _Level extends StudyLevelController {
  @override
  StudyLevel build() => const StudyLevel(year: 'L2', semester: 3);
}

ModuleRow _module(int id, String name) => ModuleRow(
  id: id,
  name: name,
  semester: 3,
  serverVersion: 1,
  localVersion: 1,
  lessonCount: 4,
  lessonsDone: 1,
  resourceCount: 0,
  languages: 'fr',
);

/// A 1.4.0 university account (track 'univ' + speciality) or a bac one.
Catalog _catalog({required bool university}) => Catalog(
  me: university
      ? const {'track': 'univ', 'speciality_id': 2, 'university_id': 1}
      : const {'track': 'bac', 'bac_stream': 'SE', 'speciality_id': 74},
  config: const {
    // the semester window is open all year (banner would show)
    'semester_banner_windows': [
      {'from': '01-01', 'to': '12-31'},
    ],
  },
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required bool university,
  String lang = 'en',
}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        connectivityProvider.overrideWith((ref) => Stream.value(true)),
        catalogValueProvider.overrideWithValue(
          _catalog(university: university),
        ),
        syncControllerProvider.overrideWith(_Sync.new),
        studyLevelProvider.overrideWith(_Level.new),
        modulesStreamProvider.overrideWith(
          (ref) => Stream.value([
            university ? _module(7, 'Geology') : _module(1, 'Physics'),
          ]),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.dark,
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: child,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('who is a university student (1.4.0 university profile)', () {
    expect(isUniversityMe(null), isFalse);
    // a new account: track defaults to 'univ' but no studies yet
    expect(isUniversityMe(const {'track': 'univ'}), isFalse);
    expect(isUniversityMe(const {'track': 'univ', 'speciality_id': 2}), isTrue);
    expect(isUniversityMe(const {'university_id': 1}), isTrue);
    expect(
      isUniversityMe(const {'track': 'bac', 'speciality_id': 74}),
      isFalse,
    );
  });

  testWidgets('onboarding stream pick: bac streams only, no University', (
    tester,
  ) async {
    for (final lang in const ['en', 'fr', 'ar']) {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Scaffold(body: StreamPickView()),
        ),
      );
      await tester.pumpAndSettle();
      final s = FhemtStrings(lang);
      expect(find.text(s.streamSE), findsOneWidget);
      for (final word in const ['University', 'Université', 'الجامعة']) {
        expect(find.textContaining(word), findsNothing);
      }
      expect(find.byIcon(Icons.account_balance_rounded), findsNothing);
      expect(find.text(s.streamGE), findsNothing); // closed: not a button
    }
  });

  testWidgets('GE open: a fourth button that picks "ge"', (tester) async {
    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('fr'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: StreamPickView(geOpen: true, onPick: (id) => picked = id)),
      ),
    );
    await tester.pumpAndSettle();
    final ge = find.text(const FhemtStrings('fr').streamGE);
    await tester.ensureVisible(ge);
    await tester.tap(ge);
    expect(picked, 'ge');
  });

  testWidgets(
    'Study tab: a university student sees their content + the calm note',
    (tester) async {
      await _pump(tester, const ModulesPage(), university: true);
      expect(find.text('Geology'), findsOneWidget);
      expect(
        find.text(
          'Fhemt is now focused on the bac. '
          'Your university content stays available here.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('Study tab: the note in French and Arabic', (tester) async {
    for (final lang in const ['fr', 'ar']) {
      await _pump(tester, const ModulesPage(), university: true, lang: lang);
      expect(
        find.text(FhemtStrings(lang).universityFrozenNote),
        findsOneWidget,
      );
    }
  });

  testWidgets('Study tab: a bac student sees no university item', (
    tester,
  ) async {
    await _pump(tester, const ModulesPage(), university: false);
    expect(find.text('Physics'), findsOneWidget);
    expect(find.byType(UniversityFrozenNote), findsNothing);
    expect(find.textContaining('university'), findsNothing);
  });

  testWidgets('Home semester banner: university only, never for bac', (
    tester,
  ) async {
    await _pump(
      tester,
      const Scaffold(body: SemesterBanner()),
      university: false,
    );
    expect(find.byType(SemesterBannerCard), findsNothing);
    await _pump(
      tester,
      const Scaffold(body: SemesterBanner()),
      university: true,
    );
    expect(find.byType(SemesterBannerCard), findsOneWidget);
  });
}
