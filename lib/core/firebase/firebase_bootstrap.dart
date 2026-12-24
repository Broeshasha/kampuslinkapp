import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../errors/crash_context.dart';
import '../logging/logger.dart';

/// Sends our logger's errors to Firebase Crashlytics.
class CrashlyticsSink implements CrashSink {
  CrashlyticsSink(this._crashlytics);

  final FirebaseCrashlytics _crashlytics;

  @override
  void record(
    Object error,
    StackTrace? stack, {
    required bool fatal,
    String? reason,
  }) => _crashlytics.recordError(error, stack, fatal: fatal, reason: reason);

  @override
  void log(String message) => _crashlytics.log(message);
}

/// Screen code + user uid on every report (CrashContext).
class CrashlyticsKeys implements CrashKeys {
  CrashlyticsKeys(this._crashlytics);

  final FirebaseCrashlytics _crashlytics;

  @override
  void setKey(String key, String value) =>
      _crashlytics.setCustomKey(key, value);

  @override
  void setUserId(String id) => _crashlytics.setUserIdentifier(id);
}

/// Reports are collected from release builds only (debug runs on the
/// founder's PC would only add noise).
const crashCollectionEnabled = !kDebugMode;

/// Starts Firebase (Android uses google-services.json) and plugs
/// Crashlytics into the logger. Never blocks start-up for long and never
/// throws: a failure is logged and the app continues without it.
/// Slower than [patience] (weak phones): the start goes on, and when
/// Firebase is ready after all, crash reports are plugged in and [onLate]
/// runs (push taps, banner, token), instead of being lost until next start.
Future<void> initFirebase({
  void Function()? onLate,
  Duration patience = const Duration(seconds: 5),
  @visibleForTesting Future<void> Function()? start,
  @visibleForTesting Future<void> Function()? plug,
}) async {
  if (kIsWeb) {
    await _initWeb();
    return;
  }
  final attach = plug ?? _plugCrashlytics;
  try {
    final ready = start != null ? start() : Firebase.initializeApp().then<void>((_) {});
    var late = false;
    await ready.timeout(patience, onTimeout: () => late = true);
    if (!late) {
      await attach();
      return;
    }
    appLog.warn('firebase: slow start');
    unawaited(
      ready.then((_) async {
        await attach();
        onLate?.call();
      }).catchError((Object error, StackTrace stack) {
        appLog.error(error, stack, reason: 'firebase late init');
      }),
    );
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'firebase init');
  }
}

Future<void> _plugCrashlytics() async {
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(crashCollectionEnabled);
  await crashlytics.setCustomKey('build', kDebugMode ? 'debug' : 'release');
  CrashContext.attach(CrashlyticsKeys(crashlytics));
  // also sends the errors kept since start-up (before Firebase was ready)
  appLog.attachSink(CrashlyticsSink(crashlytics));
  appLog.info('firebase: ready, crashlytics ${crashCollectionEnabled ? 'on' : 'off (debug)'}');
}

/// Web: Analytics only (Crashlytics does not exist on web). The Firebase
/// WEB app config comes from the build (GitHub secrets -> --dart-define).
/// These values are public by design (they ship inside every web page);
/// missing values -> Firebase stays off on web, the app works as before.
const _webApiKey = String.fromEnvironment('FB_WEB_API_KEY');
const _webAppId = String.fromEnvironment('FB_WEB_APP_ID');
const _webProjectId = String.fromEnvironment('FB_PROJECT_ID');
const _webMeasurementId = String.fromEnvironment('FB_WEB_MEASUREMENT_ID');
const _webSenderId = String.fromEnvironment('FB_SENDER_ID', defaultValue: '649045631810');

Future<void> _initWeb() async {
  if (_webApiKey.isEmpty || _webAppId.isEmpty || _webProjectId.isEmpty || _webMeasurementId.isEmpty) {
    appLog.info('firebase: web config missing - analytics off on web');
    return;
  }
  try {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: _webApiKey,
        appId: _webAppId,
        projectId: _webProjectId,
        messagingSenderId: _webSenderId,
        measurementId: _webMeasurementId,
        authDomain: '$_webProjectId.firebaseapp.com',
        storageBucket: '$_webProjectId.firebasestorage.app',
      ),
    ).timeout(const Duration(seconds: 8));
    appLog.info('firebase: web ready (analytics)');
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'firebase web init');
  }
}
