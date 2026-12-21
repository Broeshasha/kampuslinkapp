import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../logging/logger.dart';
import '../supabase/supabase_bootstrap.dart' show supabaseEndpoint;
import 'net_health.dart';
import '../device/data_saver.dart' show SavingData;

bool _osOnline(List<ConnectivityResult> results) =>
    results.any((r) => r != ConnectivityResult.none);

/// Our own servers, asked only to CONFIRM an "offline" from the phone
/// (founder 6 Dec, build 16: Home said "Offline" while online). Never
/// *.workers.dev (often unreachable from Algerian networks). Any HTTP
/// answer, even 404, means the network works.
List<Uri> onlineProbeUrls() => [
  Uri.parse('https://files.kampus-link.com/v1/nb/schedule.json'),
  Uri.parse('https://home.kampus-link.com/'),
  if (supabaseEndpoint != null)
    Uri.parse('${supabaseEndpoint!.url}/auth/v1/health'),
];

/// true = at least one of our servers answered.
typedef ReachProbe = Future<bool> Function();

Future<bool> probeOurHosts({
  List<Uri>? urls,
  Future<http.Response> Function(Uri url)? head,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final ask = head ?? (u) => http.head(u);
  final list = urls ?? onlineProbeUrls();
  if (list.isEmpty) return false;
  final answered = Completer<bool>();
  var left = list.length;
  for (final u in list) {
    unawaited(
      ask(u)
          .timeout(timeout)
          .then((_) {
            if (!answered.isCompleted) answered.complete(true);
          })
          .catchError((Object _) {
            left--;
            if (left == 0 && !answered.isCompleted) answered.complete(false);
          }),
    );
  }
  return answered.future;
}

final reachProbeProvider = Provider<ReachProbe>((ref) => probeOurHosts);

/// The rule (C8): online unless the phone says "no network" AND none of
/// our servers answers. One server failing never means offline.
Future<bool> decideOnline(bool osOnline, ReachProbe probe) async {
  if (osOnline) return true;
  try {
    return await probe();
  } catch (_) {
    return false;
  }
}

/// true = the phone has a network. If the check itself fails we assume
/// online (no false "offline" banner) and log it: never silent.
final connectivityProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  final probe = ref.read(reachProbeProvider);
  try {
    yield await decideOnline(
      _osOnline(await connectivity.checkConnectivity()),
      probe,
    );
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'connectivity check');
    yield true;
  }
  try {
    yield* connectivity.onConnectivityChanged
        .asyncMap((r) {
          // the phone's network changed: "no data" is checked again
          if (_osOnline(r)) {
            SavingData.forget(); // Wi-Fi <-> mobile data: read again
            unawaited(NetHealth.instance.recheck());
          } else {
            NetHealth.instance.phoneOffline();
          }
          return decideOnline(_osOnline(r), probe);
        })
        .handleError(
          (Object error, StackTrace stack) =>
              appLog.error(error, stack, reason: 'connectivity stream'),
        );
  } catch (error, stack) {
    appLog.error(error, stack, reason: 'connectivity stream');
  }
});

/// true = "connected but no data" (Wi-Fi without internet, 0 balance):
/// see [NetHealth]. Follows NetHealth.instance.
final noDataProvider = Provider<bool>((ref) {
  final n = NetHealth.instance.noData;
  void changed() => ref.invalidateSelf();
  n.addListener(changed);
  ref.onDispose(() => n.removeListener(changed));
  return n.value;
});

/// Simple bool for widgets: online unless we KNOW we are offline: the phone
/// says "no network" and none of our servers answers, OR the phone says
/// online but our servers do not answer after a failed request (no data).
final isOnlineProvider = Provider<bool>(
  (ref) {
    if (ref.watch(noDataProvider)) return false;
    return switch (ref.watch(connectivityProvider)) {
      AsyncData(:final value) => value,
      _ => true,
    };
  },
);
