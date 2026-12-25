import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers.dart' show kampusApiProvider;

/// The social functions (SQL 200, 202 ...): one JSON answer `{ok, error?}`,
/// never an exception for a refusal. null = signed out / no backend.
typedef SocialRpc =
    Future<Map<String, dynamic>> Function(String name, [Map<String, dynamic>? params]);

final socialRpcProvider = Provider<SocialRpc?>(
  (ref) => ref.watch(kampusApiProvider)?.notifRpc,
);

/// ok, or why not: the server's error code, or 'offline'.
@immutable
class SocialAnswer {
  const SocialAnswer(this.data, [this.error]);
  final Map<String, dynamic> data;
  final String? error;
  bool get ok => error == null;
}

/// Calls [name]; a network problem becomes the error 'offline'.
Future<SocialAnswer> socialCall(SocialRpc? rpc, String name, [Map<String, dynamic>? params]) async {
  if (rpc == null) return const SocialAnswer({}, 'signed_out');
  try {
    final r = await rpc(name, params);
    return SocialAnswer(r, r['ok'] == true ? null : '${r['error'] ?? 'bad_answer'}');
  } catch (_) {
    return const SocialAnswer({}, 'offline');
  }
}

/// The photo check of a public note or desk, as the server answers it:
/// none (private) | pending | clean (others can see it) | blocked.
extension PhotoCheck on SocialAnswer {
  String get check => ok ? '${data['check'] ?? 'none'}' : (error == 'blocked' ? 'blocked' : 'none');

  /// The first page that cannot be published (1 = the first).
  int? get badPage => (data['page'] as num?)?.toInt();
}
