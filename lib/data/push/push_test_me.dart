import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'channel_push_test.dart' show channelTestLines;

/// Founder-only server test pushes (SQL 129 push_test_me): one push of a
/// kind ('nb', 'daily5', 'comeback', 'channel') through the SAME path as the
/// real ones (push_batch -> kl-push -> FCM), at the next 15-minute run, also
/// in a quiet time, title "Test: ...". The server checks the founder. No
/// token or user id is shown.
const pushTestKinds = ['nb', 'daily5', 'comeback', 'channel'];

String pushTestLabel(String kind) => switch (kind) {
  'nb' => 'Night Battle',
  'daily5' => 'Daily 5',
  'comeback' => 'Comeback',
  _ => 'Channel',
};

Future<List<String>> pushTestMe(
  SupabaseClient? client,
  String kind, {
  String? token,
}) async {
  if (client == null) return const ['Sign in first'];
  try {
    final res = await client
        .rpc('push_test_me', params: {'p_kind': kind, 'p_token': token})
        .timeout(const Duration(seconds: 15));
    return pushTestLines(res is Map ? res.cast<String, dynamic>() : null);
  } catch (e) {
    final s = '$e';
    if (s.contains('PGRST202') || s.contains('push_test_me')) {
      return const ['Server not ready: SQL 129 has not been run yet.'];
    }
    return ['Error: ${e.runtimeType}'];
  }
}

/// Plain lines for the founder (pure, unit-tested).
List<String> pushTestLines(Map<String, dynamic>? r) {
  if (r == null) return const ['No answer from the server'];
  final kind = '${r['kind'] ?? ''}';
  if (kind == 'channel') return channelTestLines(r);
  final out = <String>[];
  if (r['ok'] != true) {
    out.add(switch (r['error']) {
      'not_allowed' => 'Not allowed: founder only (push testers).',
      'too_soon' => 'Wait one minute between two tests.',
      'no_token' =>
        'This phone has no push token on the server: turn reminders on, '
            'then try again.',
      'signed_out' => 'Sign in first',
      'bad_kind' => 'Unknown kind.',
      final e => 'Not sent: $e',
    });
  } else if (r['queued'] == true) {
    out.add(
      'Queued: one ${pushTestLabel(kind)} test push to '
      '${r['this_phone'] == true ? 'this phone' : 'your phones'}. It comes at '
      'the next server run (every 15 min), also in a quiet time, title '
      '"Test: ...". Tap it: it opens '
      '${kind == 'nb' ? 'the Night Battle lobby' : kind == 'daily5' ? 'Daily 5' : 'the app'}.',
    );
  }
  final c = r['check'];
  if (c is Map) {
    out.add(
      'Server ${c['time'] ?? ''}: phones ${c['phones']}; quiet now: '
      '${c['quiet'] ?? 'no'}.',
    );
    if (kind == 'nb') {
      final why = <String>[
        if (c['game_night'] != true) 'no game tonight (Friday / switch off)',
        if (c['mode'] == 'off') 'no «Remind me» saved on the server',
        if ((c['phones'] as num? ?? 0) == 0) 'no phone token',
        if (c['sent_tonight'] == true) 'already sent tonight',
        if (c['quiet_at_reminder'] != null)
          'quiet time at ${c['remind_at']} (${c['quiet_at_reminder']})',
      ];
      out.add(
        'Night Battle tonight: reminder ${c['remind_at'] ?? '-'}; saved '
        'choice ${c['mode']}. ${c['would_send_tonight'] == true ? 'The real reminder WILL go out tonight.' : 'The real reminder will NOT go out tonight: ${why.join(', ')}.'}',
      );
    }
  }
  final last = r['last'];
  if (last is Map) {
    out.add(
      'Last test: ${last['kind']} asked ${last['asked']}, '
      '${last['sent'] == null ? 'not sent yet' : 'sent ${last['sent']}'}.',
    );
  }
  return out;
}
