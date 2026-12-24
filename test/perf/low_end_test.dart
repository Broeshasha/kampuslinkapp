import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/errors/crash_context.dart';
import 'package:kampuslink/core/errors/error_handlers.dart';
import 'package:kampuslink/core/json/json_isolate.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/logging/logger.dart';
import 'package:kampuslink/data/core_loop/core_loop_repository.dart';
import 'package:kampuslink/data/home/home_repository.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _gb = 1024 * 1024 * 1024;

class _FakeSink implements CrashSink {
  final records = <(Object, bool, String?)>[];
  @override
  void record(Object error, StackTrace? stack,
          {required bool fatal, String? reason}) =>
      records.add((error, fatal, reason));
  @override
  void log(String message) {}
}

class _FakeKeys implements CrashKeys {
  final keys = <String, String>{};
  String? user;
  @override
  void setKey(String key, String value) => keys[key] = value;
  @override
  void setUserId(String id) => user = id;
}

/// A lesson-like JSON of about [kb] KB (Arabic text, nested blocks).
String bigJson(int kb) {
  final blocks = <Map<String, Object>>[];
  var i = 0;
  var size = 0;
  while (size < kb * 1024) {
    final b = <String, Object>{
      'id': 'b$i',
      'type': i.isEven ? 'paragraph' : 'formula',
      'i18n': {
        'ar': {'text': 'الدرس رقم $i: التفاعلات الكيميائية والطاقة ' * 3},
        'fr': {'text': 'Leçon $i : réactions chimiques et énergie ' * 3},
      },
      'n': [i, i * 2, i * 3],
    };
    size += utf8.encode(jsonEncode(b)).length;
    blocks.add(b);
    i++;
  }
  return jsonEncode({'v': 3, 'blocks': blocks});
}

void main() {
  group('low-end decision', () {
    test('<= ~3 GB or Android low-RAM flag -> low-end; 4 GB / unknown -> not', () {
      expect(isLowEndDevice(totalMemBytes: (1.8 * _gb).round()), isTrue);
      expect(isLowEndDevice(totalMemBytes: (2.9 * _gb).round()), isTrue); // "3 GB"
      expect(isLowEndDevice(totalMemBytes: (3.7 * _gb).round()), isFalse); // "4 GB"
      expect(isLowEndDevice(totalMemBytes: 6 * _gb, lowRamFlag: true), isTrue);
      expect(isLowEndDevice(), isFalse);
      expect(isLowEndDevice(totalMemBytes: 0), isFalse);
    });

    test('student choice wins, then the server switch, then the phone', () {
      for (final server in [false, true]) {
        for (final low in [false, true]) {
          expect(decideLite(choice: LiteChoice.on, serverDefault: server, lowEnd: low), isTrue);
          expect(decideLite(choice: LiteChoice.off, serverDefault: server, lowEnd: low), isFalse);
          expect(decideLite(choice: LiteChoice.auto, serverDefault: server, lowEnd: low), server || low);
        }
      }
    });

    test('a 2 GB phone turns the lite look on, remembered for the next start', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        phase2FlagsProvider.overrideWithValue(const Phase2Flags()),
      ]);
      addTearDown(c.dispose);
      expect(c.read(liteLookProvider), isFalse);
      await c.read(deviceLowEndProvider.notifier).detect(
            probe: () async => {'totalMem': 2 * _gb, 'lowRam': false, 'cores': 4},
          );
      expect(c.read(liteLookProvider), isTrue);
      expect(prefs.getBool(deviceLowEndKey), isTrue);
      // the student can say no
      await c.read(liteChoiceProvider.notifier).set(LiteChoice.off);
      expect(c.read(liteLookProvider), isFalse);
      expect(prefs.getString(liteChoiceKey), 'off');
      // a broken probe changes nothing and never throws
      await c.read(deviceLowEndProvider.notifier).detect(probe: () async => throw StateError('x'));
      expect(c.read(deviceLowEndProvider), isTrue);
    });

    test('server switch p2_lite_default -> lite on a strong phone', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        phase2FlagsProvider.overrideWithValue(const Phase2Flags(liteDefault: true)),
      ]);
      addTearDown(c.dispose);
      expect(c.read(liteLookProvider), isTrue);
    });

    testWidgets('every FhemtLook below the app root is lite (no blur)', (t) async {
      late FhemtLookData seen;
      await t.pumpWidget(MaterialApp(
        home: FhemtDeviceLite(
          lite: true,
          // like FhemtFrame: a FhemtLook that does not ask for lite
          child: FhemtLook(
            child: Builder(builder: (context) {
              seen = FhemtLook.of(context);
              return const GlassSurface(child: SizedBox(width: 10, height: 10));
            }),
          ),
        ),
      ));
      expect(seen.lite, isTrue);
      expect(seen.blur, isFalse);
      expect(find.byType(BackdropFilter), findsNothing);
    });
  });

  group('JSON off the UI thread', () {
    test('isolate decode == inline decode (text and bytes, with hash)', () async {
      final text = bigJson(120);
      final before = debugIsolateDecodes;
      expect(await decodeJsonText(text), jsonDecode(text));
      final bytes = Uint8List.fromList(utf8.encode(text));
      final sha = sha256.convert(bytes).toString();
      expect(await decodeJsonBytes(bytes, sha: sha), jsonDecode(text));
      expect(debugIsolateDecodes - before, 2);
      await expectLater(decodeJsonBytes(bytes, sha: 'bad'), throwsA(isA<JsonHashMismatch>()));
      // small JSON stays inline
      expect(await decodeJsonText('{"a":1}'), {'a': 1});
      expect(debugIsolateDecodes - before, 3);
      await expectLater(decodeJsonText('${'x' * 60000}{'), throwsFormatException);
    });
  });

  group('crash reporting', () {
    tearDown(() {
      appLog.sink = null;
      CrashContext.reset();
    });

    testWidgets('handlers installed: Flutter + platform errors are non-fatal (the app keeps running); early errors kept until Crashlytics', (t) async {
      final oldFlutter = FlutterError.onError;
      final oldPlatform = PlatformDispatcher.instance.onError;
      final oldBuilder = ErrorWidget.builder;
      appLog.sink = null;
      installErrorHandlers(listenIsolate: false);
      try {
        // before Crashlytics exists (start-up crash)
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('early')));
        final handled = handlePlatformError(StateError('async'), StackTrace.empty);
        expect(handled, isTrue);
        final sink = _FakeSink();
        appLog.attachSink(sink);
        expect(sink.records.map((r) => '${r.$1}'), ['Bad state: early', 'Bad state: async']);
        expect(sink.records.map((r) => r.$2), [false, false]);
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('later')));
        expect(sink.records.last.$1.toString(), 'Bad state: later');
      } finally {
        FlutterError.onError = oldFlutter;
        PlatformDispatcher.instance.onError = oldPlatform;
        ErrorWidget.builder = oldBuilder;
      }
    });

    test('screen + uid known before Crashlytics are given to it; never a name', () {
      CrashContext.setScreen('lesson');
      CrashContext.setUser('2b1c-uuid');
      final keys = _FakeKeys();
      CrashContext.attach(keys);
      expect(keys.keys['screen'], 'lesson');
      expect(keys.user, '2b1c-uuid');
      CrashContext.setScreen('home');
      expect(keys.keys['screen'], 'home');
      CrashContext.setUser(null);
      expect(keys.user, '');
    });
  });

  group('start-up never waits for the network', () {
    test('Home: the saved copy comes at once while the server hangs', () async {
      SharedPreferences.setMockInitialValues({
        homeCacheKey: jsonEncode({'v': 1, 'spotlight': const [], 'shelves': const []}),
      });
      final prefs = await SharedPreferences.getInstance();
      final never = Completer<http.Response>();
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        homeFetchProvider.overrideWithValue((u, h) => never.future),
        homeTokenProvider.overrideWithValue(() => 'tok'),
      ]);
      addTearDown(c.dispose);
      final first = await c.read(homeProvider.future).timeout(const Duration(seconds: 1));
      expect(first.feed, isNotNull);
    });

    test('main(): before runApp only the phone settings are awaited', () {
      final src = File('lib/main.dart').readAsStringSync();
      final body = src.substring(src.indexOf('void main()'), src.indexOf('runApp('));
      final awaits = RegExp(r'await\s+([A-Za-z_.]+)').allMatches(body).map((m) => m.group(1)).toList();
      expect(awaits, ['SharedPreferences.getInstance', 'initUnlock']);
      expect(body, isNot(contains('await initSupabase')));
      expect(body, isNot(contains('await initFirebase')));
    });

    test('old Daily 5 copies are dropped from the settings file', () async {
      SharedPreferences.setMockInitialValues({
        'core_loop_cache:v1/daily5/se/2026-11-01.json': 'old',
        'core_loop_cache:v1/daily5/se/2026-12-04.json': 'yesterday',
        'core_loop_cache:v1/daily5/se/2026-12-09.json': 'ahead',
        'core_loop_cache:v1/starter/se.json': 'starter',
      });
      final prefs = await SharedPreferences.getInstance();
      final n = await PrefsCoreLoopCache.prune(prefs, DateTime(2026, 12, 5, 10));
      expect(n, 1);
      expect(prefs.getKeys().where((k) => k.contains('2026-11-01')), isEmpty);
      expect(prefs.getKeys(), hasLength(3));
    });
  });
}
