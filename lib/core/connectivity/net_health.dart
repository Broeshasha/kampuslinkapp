import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../errors/network_errors.dart' as network_errors;
import '../logging/logger.dart';
import 'connectivity.dart' show ReachProbe, probeOurHosts;

/// "Connected but no data" (polish pack item 1, audit A1): Wi-Fi without
/// internet, or mobile data with a 0 balance. The phone says "online", so
/// [decideOnline] trusts it, and every screen used to wait out its full
/// timeout (Home 15+15 s, a V2 chapter 30 s, brain files 12 s each).
///
/// Now: a network request that fails while the phone says online calls
/// [reportFailure]. One short probe of our own servers (3 s) decides. If none
/// answers we are in "no data": the grey offline strip shows (isOnlineProvider),
/// requests that have a saved copy are skipped at once ([skipIfNoData]) or get
/// short timeouts ([timeout]), and the probe repeats every 30 s and on resume.
/// The first request that works, or a probe that answers, ends it.
class NetHealth {
  NetHealth({ReachProbe? probe, this.recheckEvery = const Duration(seconds: 30)})
    : _probe = probe ??
          (_underTest
              // tests never ask the real internet (a test gives its own probe)
              ? (() async => true)
              : (() => probeOurHosts(timeout: const Duration(seconds: 3))));

  static final bool _underTest =
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  /// The one the app uses.
  static NetHealth instance = NetHealth();

  ReachProbe _probe;
  final Duration recheckEvery;

  /// true = the phone says online but none of our servers answers.
  final ValueNotifier<bool> noData = ValueNotifier(false);

  Future<void>? _probing;
  Timer? _timer;

  bool get isNoData => noData.value;

  /// Tests replace the probe.
  @visibleForTesting
  set probe(ReachProbe p) => _probe = p;

  /// Only real network trouble counts (not 404, not a parse error).
  static bool isNetworkError(Object e) =>
      e is NoDataSkip || network_errors.isNetworkError(e);

  /// A request failed. Probe once (never two probes at the same time).
  Future<void> reportFailure(Object error) {
    if (!isNetworkError(error) || error is NoDataSkip) return Future.value();
    if (isNoData) return Future.value();
    return _probing ??= _runProbe().whenComplete(() {
      _probing = null;
    });
  }

  /// A request worked: the network is fine again.
  void reportSuccess() {
    if (!isNoData) return;
    _set(false);
  }

  /// Ask again now (app resumed, the phone's network changed).
  Future<void> recheck() {
    if (!isNoData) return Future.value();
    return _probing ??= _runProbe().whenComplete(() {
      _probing = null;
    });
  }

  /// The phone itself says "no network": the normal offline rule takes over.
  void phoneOffline() => _set(false);

  Future<void> _runProbe() async {
    bool ok;
    try {
      ok = await _probe();
    } catch (_) {
      ok = false;
    }
    _set(!ok);
  }

  void _set(bool v) {
    if (noData.value == v) return;
    noData.value = v;
    _timer?.cancel();
    _timer = null;
    if (v) {
      appLog.info('net: connected but no data (offline strip on)');
      _timer = Timer.periodic(recheckEvery, (_) => recheck());
    } else {
      appLog.info('net: data works again');
    }
  }

  /// [normal] when things are fine; [short] while in "no data" (only for
  /// requests that have a saved copy to fall back on).
  Duration timeout(Duration normal, {Duration short = const Duration(seconds: 4)}) =>
      isNoData && short < normal ? short : normal;

  /// Throws [NoDataSkip] at once while in "no data": for requests that have a
  /// saved copy (the caller's catch shows it, no waiting).
  void skipIfNoData() {
    if (isNoData) throw const NoDataSkip();
  }

  /// Runs [request]; tells NetHealth whether the network worked.
  Future<T> guard<T>(Future<T> Function() request) async {
    try {
      final r = await request();
      reportSuccess();
      return r;
    } catch (e) {
      unawaited(reportFailure(e));
      rethrow;
    }
  }

  @visibleForTesting
  void reset() {
    _timer?.cancel();
    _timer = null;
    _probing = null;
    noData.value = false;
  }

  void dispose() {
    _timer?.cancel();
    noData.dispose();
  }
}

/// Thrown instead of a request while the phone is "connected but no data".
class NoDataSkip implements Exception {
  const NoDataSkip();
  @override
  String toString() => 'NoDataSkip: connected but no data';
}
