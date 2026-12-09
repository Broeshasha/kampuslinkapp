import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// One network call, for the founder diagnostics and the debug log.
/// Only host + path (never the query, headers or body: no tokens, no ids).
class NetCall {
  NetCall({
    required this.at,
    required this.method,
    required this.host,
    required this.path,
    this.status,
    this.error,
    required this.ms,
  });

  final DateTime at;
  final String method;
  final String host;
  final String path;
  final int? status;
  final String? error;
  final int ms;

  bool get ok => status != null && status! < 400;

  @override
  String toString() {
    final t = at.toIso8601String().substring(11, 19);
    final result = status?.toString() ?? 'ERR ${error ?? ''}';
    return '$t $method $host$path -> $result (${ms}ms)';
  }
}

/// The last [keep] network calls of this run (memory only).
class NetLog {
  NetLog._();
  static final NetLog instance = NetLog._();
  static const keep = 60;

  final _calls = <NetCall>[];
  final changes = ValueNotifier<int>(0);

  List<NetCall> get calls => List.unmodifiable(_calls);

  void add(NetCall c) {
    _calls.add(c);
    if (_calls.length > keep) _calls.removeAt(0);
    changes.value++;
    // debug builds (and live sessions): one line per call in logcat
    if (kDebugMode) debugPrint('NET $c');
  }
}

final netLog = NetLog.instance;

/// Wraps every package:http client of the app (see main.dart runWithClient)
/// and records host, status and time of each call.
class LoggingClient extends http.BaseClient {
  LoggingClient(this._inner);

  final http.Client _inner;

  static String _short(Object e) {
    final s = e.toString().split('\n').first;
    return s.length > 80 ? s.substring(0, 80) : s;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final start = DateTime.now();
    final sw = Stopwatch()..start();
    try {
      final r = await _inner.send(request);
      netLog.add(
        NetCall(
          at: start,
          method: request.method,
          host: request.url.host,
          path: request.url.path,
          status: r.statusCode,
          ms: sw.elapsedMilliseconds,
        ),
      );
      return r;
    } catch (e) {
      netLog.add(
        NetCall(
          at: start,
          method: request.method,
          host: request.url.host,
          path: request.url.path,
          error: _short(e),
          ms: sw.elapsedMilliseconds,
        ),
      );
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}
