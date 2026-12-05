import 'dart:async';
import 'dart:io' show WebSocket;

/// The live game's connection, small enough to fake in tests.
abstract class NbSocket {
  /// Text messages from kl-live; done when the socket closes.
  Stream<String> get messages;

  void send(String text);

  /// Close code once closed (4000 replaced, 4001 auth, 4003 not eligible...).
  int? get closeCode;

  Future<void> close();
}

typedef NbConnect = Future<NbSocket> Function(Uri url);

class _IoSocket implements NbSocket {
  _IoSocket(this._ws);

  final WebSocket _ws;

  @override
  Stream<String> get messages => _ws.where((m) => m is String).cast<String>();

  @override
  void send(String text) {
    if (_ws.readyState == WebSocket.open) _ws.add(text);
  }

  @override
  int? get closeCode => _ws.closeCode;

  @override
  Future<void> close() async {
    try {
      await _ws.close();
    } catch (_) {}
  }
}

/// The phone's WebSocket (dart:io). Keep-alive pings every 20 s.
Future<NbSocket> ioConnect(Uri url) async {
  final ws = await WebSocket.connect(url.toString()).timeout(const Duration(seconds: 10));
  ws.pingInterval = const Duration(seconds: 20);
  return _IoSocket(ws);
}
