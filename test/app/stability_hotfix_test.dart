import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kampuslink/core/errors/background.dart';
import 'package:kampuslink/core/errors/error_handlers.dart';
import 'package:kampuslink/core/firebase/firebase_bootstrap.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/logging/logger.dart';
import 'package:kampuslink/core/util/open_link.dart';
import 'package:kampuslink/data/home/shelves/channel_unread.dart';
import 'package:kampuslink/data/notif_v2/notif_push.dart';
import 'package:kampuslink/features/notif_v2/notif_banner.dart';
import 'package:kampuslink/ui/back_or_home.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stability hotfix (24 Dec 2026): one test per fix that has no test elsewhere.

class _Sink implements CrashSink {
  final errors = <({String error, bool fatal, String? reason})>[];
  @override
  void log(String message) {}
  @override
  void record(Object error, StackTrace? stack, {required bool fatal, String? reason}) =>
      errors.add((error: '$error', fatal: fatal, reason: reason));
}

class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  static var made = 0;
  @override
  void initState() {
    super.initState();
    made++;
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: SizedBox());
}

void main() {
  late _Sink sink;
  setUp(() => appLog.sink = sink = _Sink());
  tearDown(() => appLog.sink = null);

  test('an unexpected async error is logged as NON-fatal (the app keeps running)', () {
    expect(handlePlatformError(StateError('x'), StackTrace.current), isTrue);
    expect(sink.errors.single.fatal, isFalse);
  });

  test('saving an answer in the background: a full storage never escapes', () async {
    inBackground(Future<void>.error(StateError('disk full')), 'video answer');
    await Future<void>.delayed(Duration.zero);
    expect(sink.errors.single, (error: 'Bad state: disk full', fatal: false, reason: 'video answer'));
  });

  test('no app for a link: false, no uncaught error, no private text in the log', () async {
    // no url_launcher on this "phone": the platform call throws
    expect(await openLink(Uri.parse('mailto:a@b.dz?subject=secret')), isFalse);
    expect(sink.errors.every((e) => !e.fatal && !e.error.contains('secret')), isTrue);
  });

  group('Firebase at start', () {
    test('slow phone: the start goes on, push + crash reports are plugged in later', () async {
      final ready = Completer<void>();
      var plugged = 0, late = 0;
      await initFirebase(
        start: () => ready.future,
        plug: () async => plugged++,
        patience: const Duration(milliseconds: 10),
        onLate: () => late++,
      );
      expect((plugged, late), (0, 0));
      ready.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect((plugged, late), (1, 1));
    });

    test('normal phone: plugged once, onLate never runs', () async {
      var plugged = 0, late = 0;
      await initFirebase(start: () async {}, plug: () async => plugged++, onLate: () => late++);
      expect((plugged, late), (1, 0));
    });

    test('slow, then an error (no Google Play services): logged, never thrown', () async {
      final ready = Completer<void>();
      await initFirebase(
        start: () => ready.future,
        plug: () async {},
        patience: const Duration(milliseconds: 10),
      );
      ready.completeError(StateError('no play services'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(sink.errors.single.fatal, isFalse);
    });
  });

  test('a saved channel feed is decoded once, and again only when it changed', () async {
    final key = LocalChannelUnreadSource.feedKey('se-maths');
    SharedPreferences.setMockInitialValues({key: '{"posts":[{"id":"a"}]}'});
    final prefs = await SharedPreferences.getInstance();
    final one = LocalChannelUnreadSource.cachedPosts(prefs, 'se-maths');
    expect(one.single['id'], 'a');
    expect(identical(LocalChannelUnreadSource.cachedPosts(prefs, 'se-maths'), one), isTrue);
    await prefs.setString(key, '{"posts":[{"id":"b"}]}');
    expect(LocalChannelUnreadSource.cachedPosts(prefs, 'se-maths').single['id'], 'b');
    await prefs.setString(key, 'broken');
    expect(LocalChannelUnreadSource.cachedPosts(prefs, 'se-maths'), isEmpty);
  });

  testWidgets('the in-app banner shows and hides without rebuilding the app under it', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    _CounterState.made = 0;
    await t.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: const MaterialApp(home: NotifBannerHost(child: _Counter())),
      ),
    );
    notifBanner.value = const NotifBannerData('Fhemt', 'x', {'route': '/daily5'});
    await t.pump();
    expect(find.byKey(const ValueKey('notif-banner')), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    expect(find.byKey(const ValueKey('notif-banner')), findsNothing);
    expect(_CounterState.made, 1);
  });

  testWidgets('Back on a page opened by a notification with nothing under it goes Home', (t) async {
    Widget page(BuildContext c, String name) => Scaffold(
      body: TextButton(onPressed: () => backOrHome(c), child: Text(name)),
    );
    final router = GoRouter(
      initialLocation: '/daily5',
      routes: [
        GoRoute(path: '/home', builder: (c, _) => page(c, 'HOME')),
        GoRoute(path: '/daily5', builder: (c, _) => page(c, 'DAILY')),
      ],
    );
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await t.tap(find.text('DAILY'));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
    // normal case: a page under it -> one step back
    unawaited(router.push('/daily5'));
    await t.pumpAndSettle();
    await t.tap(find.text('DAILY'));
    await t.pumpAndSettle();
    expect(find.text('HOME'), findsOneWidget);
  });
}
