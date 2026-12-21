// Polish 7: "Get ready for offline".
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart' show isOnlineProvider;
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/sync/offline_prep.dart';
import 'package:kampuslink/features/profile/offline_prep_sheet.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late List<String> ran;
  late Set<String> failing;
  var metered = false;

  List<OfflinePrepStep> steps() => [
        for (final k in ['lessons', 'v2', 'brain', 'games', 'daily5'])
          OfflinePrepStep(k, (cancelled) async {
            if (failing.contains(k)) throw StateError(k);
            ran.add(k);
          }, estimate: k == 'lessons' ? () async => 10 << 20 : null),
      ];

  ProviderContainer make({List<OfflinePrepStep>? override}) => ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        offlinePrepStepsProvider.overrideWithValue(override ?? steps()),
        offlinePrepMeteredProvider.overrideWithValue(() async => metered),
      ]);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    ran = [];
    failing = {};
    metered = false;
  });

  test('every part in order, then Ready for offline', () async {
    final c = make();
    addTearDown(c.dispose);
    expect(c.read(offlinePrepProvider).readyAt, isNull);
    await c.read(offlinePrepProvider.notifier).start();
    expect(ran, ['lessons', 'v2', 'brain', 'games', 'daily5']);
    expect(c.read(offlinePrepProvider).readyAt, isNotNull);
    expect(c.read(offlinePrepProvider).progress, 1);
  });

  test('size first: lessons estimate + small parts', () async {
    final c = make();
    addTearDown(c.dispose);
    final b = await c.read(offlinePrepProvider.notifier).estimate();
    expect(b, (10 << 20) + 4 * 400 * 1024);
  });

  test('a failed part is kept; the next tap resumes (done parts skipped)', () async {
    failing = {'brain'};
    final c = make();
    addTearDown(c.dispose);
    await c.read(offlinePrepProvider.notifier).start();
    expect(c.read(offlinePrepProvider).failed, ['brain']);
    expect(c.read(offlinePrepProvider).readyAt, isNull);
    ran.clear();
    failing = {};
    await c.read(offlinePrepProvider.notifier).start();
    expect(ran, ['brain']);
    expect(c.read(offlinePrepProvider).readyAt, isNotNull);
  });

  test('Wi-Fi only on mobile data: nothing starts', () async {
    metered = true;
    final c = make();
    addTearDown(c.dispose);
    await c.read(offlinePrepProvider.notifier).start();
    expect(ran, isEmpty);
    expect(c.read(offlinePrepProvider).needWifi, isTrue);
    await c.read(offlinePrepProvider.notifier).start(wifiOnly: false);
    expect(ran, hasLength(5));
  });

  test('cancel stops between parts; no Ready', () async {
    late ProviderContainer c;
    c = make(override: [
      OfflinePrepStep('lessons', (_) async {
        ran.add('lessons');
        c.read(offlinePrepProvider.notifier).cancel();
      }),
      OfflinePrepStep('v2', (_) async => ran.add('v2')),
    ]);
    addTearDown(c.dispose);
    await c.read(offlinePrepProvider.notifier).start();
    expect(ran, ['lessons']);
    expect(c.read(offlinePrepProvider).readyAt, isNull);
    expect(c.read(offlinePrepProvider).running, isFalse);
  });

  testWidgets('the sheet: size, Wi-Fi only, Start -> Ready', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        offlinePrepStepsProvider.overrideWithValue(steps()),
        offlinePrepMeteredProvider.overrideWithValue(() async => false),
        isOnlineProvider.overrideWithValue(true),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: OfflinePrepSheet()),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-prep-size')), findsOneWidget);
    expect(find.byKey(const ValueKey('offline-prep-wifi')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('offline-prep-start')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('offline-prep-ready')), findsOneWidget);
    expect(find.textContaining('Ready for offline'), findsOneWidget);
  });
}
