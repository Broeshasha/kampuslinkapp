import 'dart:isolate';

/// Errors of the main isolate that escape every zone and handler (the
/// FlutterFire recipe). [on] gets them with their stack.
void listenIsolateErrors(void Function(Object error, StackTrace stack) on) {
  Isolate.current.addErrorListener(
    RawReceivePort((Object? pair) {
      if (pair is! List || pair.length < 2) return;
      final stack = pair.last;
      on(
        pair.first ?? 'isolate error',
        stack is String ? StackTrace.fromString(stack) : StackTrace.empty,
      );
    }).sendPort,
  );
}
