import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/device/data_saver.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/logging/logger.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/channels/channels_repository.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/core_loop/daily5_progress.dart';
import 'package:kampuslink/data/core_loop/streak_info.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:kampuslink/features/channels/channels_pages.dart';
import 'package:kampuslink/features/daily5/daily5_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/core/core_loop.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stability hotfix (24 Dec 2026): pages closed while loading, a phone whose
/// storage is full, an automatic sync that fails.

class _Sink implements CrashSink {
  final errors = <({String error, bool fatal, String? reason})>[];
  @override
  void log(String message) {}
  @override
  void record(Object error, StackTrace? stack, {required bool fatal, String? reason}) =>
      errors.add((error: '$error', fatal: fatal, reason: reason));
}

class _Repo implements CoreLoopRepository {
  var broken = true;
  var answersSaved = 0, doneSaved = 0;

  @override
  String algiersDay() => '2026-12-24';
  @override
  Future<List<GameQuestion>?> loadDaily5(String stream, String lang) async => [
    for (var i = 0; i < 5; i++)
      GameQuestion(question: 'Q$i', options: const ['a', 'b'], correct: 0, questionId: i + 1),
  ];
  @override
  Future<void> recordAnswers(
    List<GameQuestion> questions,
    List<int> answers, {
    String source = '',
  }) async => answersSaved++;
  @override
  Future<void> recordDaily5Done({
    required String stream,
    required int score,
    required int seconds,
  }) async {
    if (broken) throw StateError('disk full');
    doneSaved++;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sync extends SyncController {
  @override
  Future<void> syncNow({bool force = false, bool auto = false}) async {}
}

class _Streak extends StreakController {
  @override
  Future<StreakInfo?> build() async => null;
  @override
  Future<void> refresh() async {}
}

Widget _app(Widget child, List<Override> overrides) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: child,
  ),
);

void main() {
  late _Sink sink;
  late SharedPreferences prefs;
  setUp(() async {
    appLog.sink = sink = _Sink();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });
  tearDown(() => appLog.sink = null);

  testWidgets('channel closed while the network is slow: no error afterwards', (t) async {
    final answer = Completer<http.Response>();
    await t.pumpWidget(
      _app(const ChannelFeedPage(channelId: 'se-maths'), [
        sharedPrefsProvider.overrideWithValue(prefs),
        isOnlineProvider.overrideWithValue(true),
        channelsRepositoryProvider.overrideWithValue(
          ChannelsRepository(prefs: prefs, http: (_, _, _, [_]) => answer.future, token: () => null),
        ),
      ]),
    );
    await t.pump();
    await t.pumpWidget(const SizedBox()); // back
    answer.complete(http.Response('{}', 200));
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('Daily 5 finish with a full storage: Try again works, answers saved once', (t) async {
    await prefs.setString(
      daily5ProgressKey,
      '{"day":"2026-12-24","answers":[0,0,0,0,0],"done":false,"score":0}',
    );
    final repo = _Repo();
    await t.pumpWidget(
      _app(const Daily5Page(), [
        sharedPrefsProvider.overrideWithValue(prefs),
        isOnlineProvider.overrideWithValue(true),
        catalogValueProvider.overrideWithValue(const Catalog(me: {'bac_stream': 'm'})),
        coreLoopRepositoryProvider.overrideWithValue(repo),
        syncControllerProvider.overrideWith(_Sync.new),
        streakProvider.overrideWith(_Streak.new),
      ]),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(t.takeException(), isNull);
    expect(sink.errors.where((e) => e.reason == 'daily5 finish'), isNotEmpty);
    expect(repo.doneSaved, 0);
    repo.broken = false;
    await t.pump(const Duration(seconds: 6)); // "taking long" words + Try again
    await t.tap(find.byWidgetPredicate((w) => w is FilledButton || w is OutlinedButton).first);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect((repo.answersSaved, repo.doneSaved), (1, 1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });

  test('automatic sync: a phone error is logged, never thrown', () async {
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        dataSaverProvider.overrideWith((ref) => throw StateError('database is locked')),
      ],
    );
    addTearDown(c.dispose);
    await c.read(syncControllerProvider.notifier).syncNow(auto: true);
    expect(sink.errors.single.reason, 'auto sync');
    expect(sink.errors.single.fatal, isFalse);
  });
}
