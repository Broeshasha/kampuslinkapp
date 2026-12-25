import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../providers.dart' show kampusApiProvider;

/// The founder functions of SQL 155 (NOTIF_V2_INTERFACE.md "Founder
/// functions"). The SERVER decides who is admin: every function checks
/// kl_notif_admins again; the app only hides what the server would refuse.
/// No key in the app. Every answer is `{ok, ...}`; a network error throws.
typedef NotifRpc = Future<Map<String, dynamic>> Function(String name, [Map<String, dynamic>? params]);

class NotifAdminApi {
  NotifAdminApi(this._rpc);

  final NotifRpc _rpc;

  Future<Map<String, dynamic>> whoami() => _rpc('notif_admin_whoami');

  /// p = {id?, title: {ar,fr,en}, body: {..}, route, audience, starts_at, ends_at, push, card}
  Future<Map<String, dynamic>> save(Map<String, dynamic> p) => _rpc('notif_broadcast_save', {'p': p});

  Future<Map<String, dynamic>> preview(int id) => _rpc('notif_broadcast_preview', {'p_id': id});

  Future<Map<String, dynamic>> send(int id, int confirmN) =>
      _rpc('notif_broadcast_send', {'p_id': id, 'p_confirm_n': confirmN});

  Future<Map<String, dynamic>> cancel(int id) => _rpc('notif_broadcast_cancel', {'p_id': id});

  Future<Map<String, dynamic>> list({int limit = 20}) => _rpc('notif_broadcast_list', {'p_limit': limit});

  Future<Map<String, dynamic>> stats({int days = 7}) => _rpc('notif_admin_stats', {'p_days': days});

  Future<Map<String, dynamic>> testMe(String kind, [String? form]) =>
      _rpc('notif_test_me', {'p_kind': kind, 'p_form': form});
}

/// null = no backend yet (Supabase starts in the background).
final notifAdminApiProvider = Provider<NotifAdminApi?>((ref) {
  final api = ref.watch(kampusApiProvider);
  return api == null ? null : NotifAdminApi(api.notifRpc);
});

/// The server's answer to notif_admin_whoami(). [failed] = no answer
/// (offline / error): treated as "not admin", the page offers a retry.
class NotifWhoami {
  const NotifWhoami({this.admin = false, this.tester = false, this.mode, this.failed = false});

  static const none = NotifWhoami();

  final bool admin;
  final bool tester;
  final String? mode;
  final bool failed;
}

/// Asked once per signed-in account and kept for the session (it is built
/// again only when the account changes, or on Retry). Guests and signed-out
/// users are never asked (no call at all).
final notifAdminProvider = FutureProvider<NotifWhoami>((ref) async {
  final auth = ref.watch(authControllerProvider);
  if (!auth.signedIn || auth.isGuest) return NotifWhoami.none;
  final api = ref.watch(notifAdminApiProvider);
  if (api == null) return NotifWhoami.none;
  try {
    final r = await api.whoami();
    return NotifWhoami(
      admin: r['ok'] == true && r['admin'] == true,
      tester: r['tester'] == true,
      mode: r['mode'] as String?,
    );
  } catch (_) {
    return const NotifWhoami(failed: true);
  }
});

/// The entry point (Me > Settings): true only on the server's yes.
final isNotifAdminProvider = Provider<bool>((ref) => ref.watch(notifAdminProvider).value?.admin == true);

// ------------------------------------------------------------ validation

/// Bac stream codes (kl_bac_streams, lower case as the server compares), for
/// the founder's own page only while the server's list is not read yet.
const notifAdminStreams = ['se', 'm', 'mtm', 'ge', 'lp', 'le'];
const notifAdminLangs = ['ar', 'fr', 'en'];

/// Test kinds and forms (notif_test_me in SQL 155); the first form is the
/// server's default.
const notifTestForms = <String, List<String>>{
  'study': ['daily5', 'streak', 'regular', 'comeback', 'comeback_q', 'fresh_start'],
  'channels': ['one', 'multi'],
  'nb': ['nb_before', 'nb_start'],
  'challenge': ['single', 'group'],
  'broadcast': ['card'],
};

final _routeRe = RegExp(r'^/[A-Za-z0-9/_?=&,.%:-]{0,199}$');

/// The same rules as notif_broadcast_save (SQL 155), checked before the
/// call so the founder sees the problem at once. Returns null when OK, else
/// a short English message. [now] for tests.
String? validateBroadcast({
  required Map<String, String> title,
  required Map<String, String> body,
  required String route,
  required String audience,
  required Set<String> picks,
  required DateTime startsAt,
  required DateTime endsAt,
  required DateTime now,
}) {
  var any = false;
  for (final l in notifAdminLangs) {
    final t = (title[l] ?? '').trim(), b = (body[l] ?? '').trim();
    if (t.isEmpty && b.isEmpty) continue;
    any = true;
    final up = l.toUpperCase();
    if (t.isEmpty || b.isEmpty) return '$up: write both a title and a text (or leave both empty).';
    if (t.length > 50) return '$up: the title is too long (${t.length} / 50).';
    if (b.length > 140) return '$up: the text is too long (${b.length} / 140).';
    if (t.contains('{name}') || b.contains('{name}')) return 'No {name}: announcements never use names.';
  }
  if (!any) return 'Write the announcement in at least one language.';
  final r = route.trim();
  if (r.isNotEmpty && !_routeRe.hasMatch(r)) {
    return 'The link must start with / (example: /daily5), no spaces.';
  }
  if (audience != 'all' && picks.isEmpty) {
    return audience == 'streams' ? 'Pick at least one stream.' : 'Pick at least one language.';
  }
  if (startsAt.isBefore(now.subtract(const Duration(minutes: 5)))) return 'The start is in the past.';
  if (!endsAt.isAfter(startsAt)) return 'The end must be after the start.';
  if (endsAt.isAfter(startsAt.add(const Duration(days: 14)))) return 'At most 14 days between start and end.';
  return null;
}

/// The `p` of notif_broadcast_save (only the languages that are filled).
Map<String, dynamic> broadcastPayload({
  int? id,
  required Map<String, String> title,
  required Map<String, String> body,
  required String route,
  required String audience,
  required Set<String> picks,
  required DateTime startsAt,
  required DateTime endsAt,
  required bool push,
  required bool card,
}) {
  final t = <String, String>{}, b = <String, String>{};
  for (final l in notifAdminLangs) {
    final tt = (title[l] ?? '').trim(), bb = (body[l] ?? '').trim();
    if (tt.isEmpty && bb.isEmpty) continue;
    t[l] = tt;
    b[l] = bb;
  }
  final ordered = [
    if (audience == 'streams')
      ...[
        for (final x in notifAdminStreams)
          if (picks.contains(x)) x,
        // a stream newer than this build
        for (final x in picks)
          if (!notifAdminStreams.contains(x)) x,
      ]
    else
      for (final x in notifAdminLangs)
        if (picks.contains(x)) x,
  ];
  return {
    'id': ?id,
    'title': t,
    'body': b,
    'route': route.trim().isEmpty ? null : route.trim(),
    'audience': switch (audience) {
      'streams' => {'streams': ordered},
      'langs' => {'langs': ordered},
      _ => {'all': true},
    },
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
    'push': push,
    'card': card,
  };
}

/// Server error codes -> one calm English line.
String notifAdminError(Map<String, dynamic> r) => switch (r['error']) {
  'not_allowed' => 'Not allowed for this account.',
  'signed_out' => 'Sign in first.',
  'text_missing' => 'Write a title and a text.',
  'bad_lang' => 'Unknown language: ${r['lang']}.',
  'bad_length' => '${(r['lang'] ?? '').toString().toUpperCase()}: title 1-50, text 1-140 characters.',
  'no_names' => 'No {name}: announcements never use names.',
  'bad_route' => 'The link is not valid.',
  'bad_audience' => 'The audience is not valid.',
  'bad_time' => 'Check the start and end times (not in the past, end after start, at most 14 days).',
  'not_a_draft' => 'This announcement is no longer a draft.',
  'not_found' => 'Not found (maybe deleted).',
  'not_cancellable' => 'It can no longer be cancelled.',
  'one_per_day' =>
    'Another push announcement already starts that day (max 1 a day). Pick another day or turn push off.',
  'bad_kind' => 'Unknown kind.',
  'bad_form' => 'Unknown form.',
  'too_soon' => 'Wait 20 seconds between two tests.',
  'bad_answer' => 'The server sent an odd answer. Try again.',
  final e => 'Error: ${e ?? 'unknown'}',
};
