// TM technology option (+22): asked once in Study, a row until chosen,
// changeable later.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/profile/tech_option.dart';
import 'package:kampuslink/data/prompts/prompts.dart' show PromptSession;
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:kampuslink/features/modules/tech_option_sheet.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Sync extends SyncController {
  static var changed = 0;
  @override
  SyncState build() => const SyncState();
  @override
  Future<void> modulesChanged() async => changed++;
}

class _Auth extends AuthController {
  @override
  AuthView build() => const AuthView.user('u1');
}

void main() {
  late SharedPreferences prefs;
  late List<String> calls;
  Object? Function(String name, Map<String, dynamic>? p)? server;
  String? option;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    calls = [];
    option = null;
    _Sync.changed = 0;
    server = (name, p) {
      if (name == 'set_my_tech_option') {
        option = p!['p_option'] as String;
        return {'ok': true, 'option': option};
      }
      return {'needed': option == null, 'option': option, 'options': techOptionCodes};
    };
  });

  Future<void> pump(WidgetTester t, {bool tm = true, String lang = 'fr', double scale = 1}) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(_Auth.new),
          isTmStudentProvider.overrideWithValue(tm),
          syncControllerProvider.overrideWith(_Sync.new),
          techOptionRpcProvider.overrideWithValue((name, p) async {
            calls.add(name);
            return server!(name, p);
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.dark,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: ListView(children: const [TechOptionStudyRow()])),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  final sheet = find.byType(TechOptionSheet);
  final row = find.byKey(const ValueKey('tech-option-row'));

  testWidgets('asked once; closed = the row stays, no second sheet that day', (t) async {
    await pump(t);
    expect(sheet, findsOneWidget);
    expect(find.text('Génie des procédés'), findsOneWidget);
    Navigator.of(t.element(sheet)).pop();
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(option, isNull);
    await pump(t); // the app again, the same day
    expect(sheet, findsNothing);
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('tech-electrical')));
    await t.pumpAndSettle();
    expect(option, 'electrical');
    expect(sheet, findsNothing);
    expect(row, findsNothing);
    expect(_Sync.changed, 1); // the list of subjects is read again
    await pump(t);
    expect(row, findsNothing);
    expect(sheet, findsNothing);
  });

  testWidgets('not saved: said calmly, nothing changes', (t) async {
    await pump(t);
    server = (_, _) => throw StateError('offline');
    await t.tap(find.byKey(const ValueKey('tech-civil')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tech-failed')), findsOneWidget);
    expect(_Sync.changed, 0);
  });

  testWidgets('another stream, or a server without it: nothing at all', (t) async {
    await pump(t, tm: false);
    expect(calls, isEmpty);
    expect(row, findsNothing);
    server = (_, _) => throw StateError('PGRST202');
    await pump(t);
    expect(sheet, findsNothing);
    expect(row, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('not on a day when the Play rating was asked', (t) async {
    await prefs.setString(PromptSession.reviewDayKey, '${DateTime.now().toUtc().add(const Duration(hours: 1))}'.substring(0, 10));
    await pump(t);
    expect(sheet, findsNothing);
    expect(row, findsOneWidget);
  });

  for (final lang in ['ar', 'fr', 'en']) {
    testWidgets('320 dp, big letters, $lang: nothing overflows', (t) async {
      await pump(t, lang: lang, scale: 1.6);
      expect(sheet, findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
