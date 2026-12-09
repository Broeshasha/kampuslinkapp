import 'dart:io';

/// Connecting to a server may take at most this long (poor networks:
/// fail fast and use the copy on the phone / the other address, instead
/// of a spinner for the system's ~2 minutes). Each call still has its own
/// total timeout (10-20 s) on top.
const httpConnectTimeout = Duration(seconds: 8);

/// Every HttpClient of the app (package:http, Supabase, CDN) gets the
/// connect timeout. Idle sockets close after 15 s (less memory/radio).
void installHttpTimeouts() {
  HttpOverrides.global = _Timeouts(HttpOverrides.current);
}

class _Timeouts extends HttpOverrides {
  _Timeouts(this._previous);

  final HttpOverrides? _previous;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client =
        _previous?.createHttpClient(context) ?? super.createHttpClient(context);
    client.connectionTimeout ??= httpConnectTimeout;
    client.idleTimeout = const Duration(seconds: 15);
    return client;
  }
}
