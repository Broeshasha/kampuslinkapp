import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// Founder-only "Test channel push" (Reminders diagnostics). SQL 121
/// channel_push_test_me: the server checks the founder (push testers /
/// app_config push_channel_testers fingerprints), answers what a REAL
/// channel push would do right now for this account, and (send) queues ONE
/// channel push to this phone. push_batch sends it at the next 15-minute run
/// of kl-push, with the real channel text. No token or user id is shown.
Future<List<String>> channelPushTest(
  SupabaseClient? client, {
  String? token,
  bool send = true,
}) async {
  if (client == null) return const ['Sign in first'];
  try {
    final res = await client
        .rpc('channel_push_test_me', params: {'p_token': token, 'p_send': send})
        .timeout(const Duration(seconds: 15));
    return channelTestLines(res is Map ? res.cast<String, dynamic>() : null);
  } catch (e) {
    final s = '$e';
    if (s.contains('PGRST202') || s.contains('channel_push_test_me')) {
      return const ['Server not ready: SQL 121 has not been run yet.'];
    }
    return ['Error: ${e.runtimeType}'];
  }
}

String _yn(Object? v, String yes, String no) => v == true ? yes : no;

/// Plain lines for the founder (pure, unit-tested).
List<String> channelTestLines(Map<String, dynamic>? r) {
  if (r == null) return const ['No answer from the server'];
  final out = <String>[];
  final error = r['error'];
  if (r['ok'] != true) {
    out.add(switch (error) {
      'not_allowed' =>
        'Not allowed: founder only (SQL 121 push_channel_testers).',
      'too_soon' => 'Wait one minute between two tests.',
      'no_token' =>
        'This phone has no push token on the server: turn reminders on, '
            'then try again.',
      'signed_out' => 'Sign in first',
      _ => 'Not sent: $error',
    });
  } else if (r['queued'] == true) {
    out.add(
      'Queued: one channel push (${r['channel']}) to '
      '${r['this_phone'] == true ? 'this phone' : 'your phones'}. It comes at '
      'the next server run (every 15 min), also in a quiet time (it is a '
      'test). Tap it: it opens the channel.',
    );
  }
  final c = r['check'];
  if (c is Map) {
    final quiet = c['quiet'];
    final why = <String>[
      if (c['switch_on'] != true) 'switch OFF',
      if (quiet != null) 'quiet time ($quiet)',
      if (c['window_open'] != true)
        'outside the channel window (13:05-21:59, school hours; '
            'Ramadan 22:00-23:15)',
      if ((c['bell_channels'] as num? ?? 0) == 0) 'no bell ON',
      if ((c['sent_today'] as num? ?? 0) >= (c['max_day'] as num? ?? 3))
        'already ${c['sent_today']} today',
      // SQL 125: 60 minutes between two channel pushes (Ramadan: 1 a day)
      if (c['spaced'] == false) 'last channel push less than 60 min ago',
      if ((c['phones'] as num? ?? 0) == 0) 'no phone token',
    ];
    out.add(
      'Server check ${c['time'] ?? ''}: switch '
      '${_yn(c['switch_on'], 'ON', 'OFF')}; quiet: ${quiet ?? 'no'}; '
      'window ${_yn(c['window_open'], 'open', 'closed')}; bells ON '
      '${c['bell_channels']}; sent today ${c['sent_today']}/${c['max_day']}; '
      'phones ${c['phones']}; Ramadan ${_yn(c['ramadan'], 'yes', 'no')}.',
    );
    out.add(
      c['would_send_now'] == true
          ? 'A real channel push WOULD go out now.'
          : 'A real channel push would NOT go out now: ${why.join(', ')}.',
    );
  }
  final last = r['last'];
  if (last is Map) {
    out.add(
      'Last test: asked ${last['asked']}, '
      '${last['sent'] == null ? 'not sent yet' : 'sent ${last['sent']}'} '
      '(${last['channel']}).',
    );
  }
  return out;
}
