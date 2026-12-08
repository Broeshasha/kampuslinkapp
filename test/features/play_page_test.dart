import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/features/play/play_page.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget child, {String lang = 'en'}) => MaterialApp(
  theme: FhemtTheme.light(),
  locale: Locale(lang),
  supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: Scaffold(body: child),
);

void _phone(WidgetTester t, {double scale = 1}) {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

PlayView _full({VoidCallback? onPlay, ValueChanged<PlaySubject>? onSubject}) =>
    PlayView(
      nightBattle: const Text('NB card'),
      quickMatch: QuickMatch(
        botLevel: 12,
        moduleId: 3001,
        subjectName: 'Mathématiques',
        onPlay: onPlay ?? () {},
      ),
      subjects: const [
        PlaySubject(moduleId: 3001, name: 'Mathématiques'),
        PlaySubject(moduleId: 3002, name: 'Physique'),
      ],
      onSubject: onSubject ?? (_) {},
      onChallenge: () {},
      league: const Text('league card'),
    );

void main() {
  testWidgets('every part, the bot labelled as a program', (t) async {
    _phone(t);
    PlaySubject? opened;
    var played = 0;
    await t.pumpWidget(
      _app(_full(onPlay: () => played++, onSubject: (s) => opened = s)),
    );
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('NB card'), findsOneWidget);
    expect(find.text('Quick match'), findsOneWidget);
    expect(find.text('Fhemt bot · level 12'), findsOneWidget);
    expect(find.textContaining('not a person'), findsOneWidget);
    expect(find.text('Physique'), findsOneWidget);
    expect(find.text('Challenge a friend'), findsOneWidget);
    await t.tap(find.text('Play now'));
    expect(played, 1);
    await t.tap(find.byKey(const ValueKey('play-subject-3002')));
    expect(opened?.moduleId, 3002);
    await t.scrollUntilVisible(find.text('league card'), 200);
    expect(find.text('league card'), findsOneWidget);
    expect(find.byKey(const ValueKey('play-soon')), findsNothing);
  });

  for (final lang in ['ar', 'fr']) {
    testWidgets('fits at text x1.3 ($lang, RTL in Arabic)', (t) async {
      _phone(t, scale: 1.3);
      await t.pumpWidget(_app(_full(), lang: lang));
      expect(t.takeException(), isNull);
      expect(
        Directionality.of(t.element(find.byType(PlayView))),
        lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
      );
      // buttons at least 48 dp
      final b = find.byType(FilledButton);
      expect(t.getSize(b.first).height, greaterThanOrEqualTo(48));
      final tile = find.byKey(const ValueKey('play-subject-3001'));
      expect(t.getSize(tile).height, greaterThanOrEqualTo(48));
    });
  }

  testWidgets('nothing on (switches off): one calm card, no fake data', (
    t,
  ) async {
    _phone(t);
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          phase2FlagsProvider.overrideWithValue(const Phase2Flags()),
          bacStreamProvider.overrideWithValue('se'),
          visibleModulesProvider.overrideWithValue(const AsyncData([])),
        ],
        child: _app(const PlayPage()),
      ),
    );
    await t.pump();
    expect(find.byKey(const ValueKey('play-soon')), findsOneWidget);
    expect(find.byKey(const ValueKey('play-quick-match')), findsNothing);
    expect(find.text('Challenge a friend'), findsNothing);
  });
}
