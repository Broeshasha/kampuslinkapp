import 'package:flutter/foundation.dart';

/// Where errors go beyond the phone (Crashlytics is plugged in later).
abstract interface class CrashSink {
  void record(
    Object error,
    StackTrace? stack, {
    required bool fatal,
    String? reason,
  });
  void log(String message);
}

/// One logger for the whole app. Keeps the last 200 lines in memory
/// (useful for "report a problem") and forwards to the crash sink.
class AppLogger {
  AppLogger._();
  static final AppLogger instance = AppLogger._();
  static const _keep = 200;

  CrashSink? sink;
  final _recent = <String>[];

  /// Errors from before the crash sink exists (Crashlytics starts after
  /// the first frame): a start-up crash must reach us too.
  static const _keepEarly = 20;
  final _early = <_Early>[];

  /// Plugs [s] in and sends the errors kept since start-up.
  void attachSink(CrashSink s) {
    sink = s;
    final early = List.of(_early);
    _early.clear();
    for (final e in early) {
      try {
        s.record(e.error, e.stack, fatal: e.fatal, reason: e.reason);
      } catch (_) {
        // Logging must never crash the app.
      }
    }
  }

  List<String> get recent => List.unmodifiable(_recent);

  /// The last warning / error line (the debug red banner listens).
  final lastProblem = ValueNotifier<String?>(null);

  void info(String message) => _write('I', message, forward: true);

  void warn(String message) => _write('W', message, forward: true);

  void error(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? reason,
  }) {
    _write(fatal ? 'F' : 'E', '${reason ?? 'error'}: $error', forward: false);
    final s = sink;
    if (s == null) {
      if (_early.length < _keepEarly) {
        _early.add(_Early(error, stack, fatal, reason));
      }
      return;
    }
    try {
      s.record(error, stack, fatal: fatal, reason: reason);
    } catch (_) {
      // Logging must never crash the app.
    }
  }

  void _write(String level, String message, {required bool forward}) {
    final line = '${DateTime.now().toIso8601String()} $level $message';
    _recent.add(line);
    if (_recent.length > _keep) _recent.removeAt(0);
    // warnings and errors also reach logcat in release (no personal data
    // in these lines): a live session must see why something failed
    if (kDebugMode || level != 'I') debugPrint('FHEMT $line');
    if (level != 'I') lastProblem.value = line;
    if (!forward) return;
    try {
      sink?.log(line);
    } catch (_) {
      // Logging must never crash the app.
    }
  }
}

final appLog = AppLogger.instance;

class _Early {
  _Early(this.error, this.stack, this.fatal, this.reason);
  final Object error;
  final StackTrace? stack;
  final bool fatal;
  final String? reason;
}
