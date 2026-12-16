import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/data/notif_v2/notif_admin.dart';
import 'package:kampuslink/features/notif_v2/founder_notifs_page.dart';

/// A fake RPC layer: records every call; answers come from [answers]
/// (a function per RPC name, may look at the params / call count).
class FakeRpc {
  final calls = <(String, Map<String, dynamic>?)>[];
  final answers = <String, Map<String, dynamic> Function(Map<String, dynamic>? p)>{};

  Future<Map<String, dynamic>> call(String name, [Map<String, dynamic>? p]) async {
    calls.add((name, p));
    final a = answers[name];
    if (a == null) return {'ok': false, 'error': 'no_fake'};
    return a(p);
  }

  List<Map<String, dynamic>?> of(String name) => [
    for (final c in calls)
      if (c.$1 == name) c.$2,
  ];
}

class _Auth extends AuthController {
  _Auth(this.view);
  final AuthView view;
  @override
  AuthView build() => view;
}

FakeRpc _admin() =>
    FakeRpc()..answers['notif_admin_whoami'] = ((_) => {'ok': true, 'admin': true, 'tester': true, 'mode': 'shadow'});

Widget _app(FakeRpc rpc, {AuthView auth = const AuthView.user('u1')}) => ProviderScope(
  overrides: [
    authControllerProvider.overrideWith(() => _Auth(auth)),
    notifAdminApiProvider.overrideWithValue(NotifAdminApi(rpc.call)),
  ],
  child: const MaterialApp(home: FounderNotifsPage()),
);

Future<void> _pump(WidgetTester t, FakeRpc rpc, {Size size = const Size(420, 900)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(_app(rpc));
  await t.pumpAndSettle();
}

Future<void> _fillFr(WidgetTester t) async {
  await t.enterText(find.byKey(const Key('nf-title-fr')), 'Bac blanc');
  await t.enterText(find.byKey(const Key('nf-body-fr')), 'Le bac blanc commence demain.');
  await t.pump();
}

Future<void> _tap(WidgetTester t, String key) async {
  final f = find.byKey(Key(key));
  if (f.evaluate().isEmpty) {
    // lazily built list: scroll down until the widget exists
    await t.dragUntilVisible(f, find.byType(ListView).last, const Offset(0, -300));
  }
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  group('access', () {
    testWidgets('non-admin sees only "not available"', (t) async {
      final rpc = FakeRpc()..answers['notif_admin_whoami'] = (_) => {'ok': true, 'admin': false, 'tester': false};
      await _pump(t, rpc);
      expect(find.byKey(const Key('nf-not-available')), findsOneWidget);
      expect(find.byKey(const Key('nf-tab-compose')), findsNothing);
      expect(find.byKey(const Key('nf-retry')), findsNothing);
      expect(rpc.calls.map((c) => c.$1), ['notif_admin_whoami']);
    });

    testWidgets('guest: no call at all, not available', (t) async {
      final rpc = _admin();
      t.view.physicalSize = const Size(420, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_app(rpc, auth: const AuthView.user('g', isGuest: true)));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('nf-not-available')), findsOneWidget);
      expect(rpc.calls, isEmpty);
    });

    testWidgets('offline whoami: not available + retry, then admin', (t) async {
      final rpc = FakeRpc();
      var n = 0;
      rpc.answers['notif_admin_whoami'] = (_) {
        if (n++ == 0) throw Exception('offline');
        return {'ok': true, 'admin': true, 'mode': 'off'};
      };
      await _pump(t, rpc);
      expect(find.byKey(const Key('nf-not-available')), findsOneWidget);
      await _tap(t, 'nf-retry');
      expect(find.byKey(const Key('nf-tab-compose')), findsOneWidget);
      expect(find.textContaining('mode: off'), findsOneWidget);
    });
  });

  group('compose validation (pure)', () {
    final now = DateTime(2026, 12, 16, 10);
    String? v({
      Map<String, String> title = const {'fr': 'Titre'},
      Map<String, String> body = const {'fr': 'Texte'},
      String route = '',
      String audience = 'all',
      Set<String> picks = const {},
      DateTime? start,
      DateTime? end,
    }) => validateBroadcast(
      title: title,
      body: body,
      route: route,
      audience: audience,
      picks: picks,
      startsAt: start ?? now,
      endsAt: end ?? now.add(const Duration(days: 1)),
      now: now,
    );

    test('rules of SQL 155', () {
      expect(v(), isNull);
      expect(v(title: const {}, body: const {}), contains('at least one language'));
      expect(v(title: const {'fr': 'x'}, body: const {}), contains('both'));
      expect(v(title: {'fr': 'x' * 51}), contains('title is too long'));
      expect(v(body: {'fr': 'x' * 141}), contains('text is too long'));
      expect(v(body: const {'fr': 'Salut {name}'}), contains('{name}'));
      expect(v(route: 'daily5'), contains('start with /'));
      expect(v(route: '/daily 5'), contains('start with /'));
      expect(v(route: '/daily5'), isNull);
      expect(v(audience: 'streams'), contains('stream'));
      expect(v(audience: 'langs', picks: {'ar'}), isNull);
      expect(v(start: now.subtract(const Duration(hours: 1))), contains('past'));
      expect(v(end: now), contains('after the start'));
      expect(v(end: now.add(const Duration(days: 15))), contains('14 days'));
    });

    test('payload: only filled languages, audience shape, UTC times', () {
      final p = broadcastPayload(
        id: 7,
        title: const {'ar': '', 'fr': ' Titre ', 'en': ''},
        body: const {'ar': '', 'fr': 'Texte', 'en': ''},
        route: '',
        audience: 'streams',
        picks: {'m', 'se'},
        startsAt: now,
        endsAt: now.add(const Duration(hours: 2)),
        push: true,
        card: false,
      );
      expect(p['id'], 7);
      expect(p['title'], {'fr': 'Titre'});
      expect(p['route'], isNull);
      expect(p['audience'], {
        'streams': ['se', 'm'],
      });
      expect((p['starts_at'] as String).endsWith('Z'), isTrue);
      expect(p['card'], false);
      expect(
        broadcastPayload(
          title: const {},
          body: const {},
          route: '/x',
          audience: 'all',
          picks: const {},
          startsAt: now,
          endsAt: now,
          push: true,
          card: true,
        ).containsKey('id'),
        isFalse,
      );
    });
  });

  testWidgets('compose: validation error shown, nothing sent', (t) async {
    final rpc = _admin();
    await _pump(t, rpc);
    await t.enterText(find.byKey(const Key('nf-title-fr')), 'Salut {name}');
    await t.enterText(find.byKey(const Key('nf-body-fr')), 'Texte');
    await _tap(t, 'nf-preview');
    expect(find.byKey(const Key('nf-error')), findsOneWidget);
    expect(find.textContaining('{name}'), findsWidgets);
    expect(rpc.of('notif_broadcast_save'), isEmpty);
  });

  testWidgets('preview -> "Are you sure? (N students)" -> send with confirm N', (t) async {
    final rpc = _admin()
      ..answers['notif_broadcast_save'] = ((_) => {'ok': true, 'id': 41, 'status': 'draft'})
      ..answers['notif_broadcast_preview'] = ((_) => {
        'ok': true,
        'id': 41,
        'status': 'draft',
        'n': 120,
        'with_push': 100,
        'card_only': 20,
        'by_lang': {'fr': 120},
        'by_stream': {'se': 70, 'm': 50},
      })
      ..answers['notif_broadcast_send'] = ((p) => {'ok': true, 'id': 41, 'status': 'scheduled', 'n': p!['p_confirm_n']})
      ..answers['notif_broadcast_list'] = ((_) => {'ok': true, 'items': []});
    await _pump(t, rpc);
    await _fillFr(t);
    await _tap(t, 'nf-preview');
    final saved = rpc.of('notif_broadcast_save').single!['p'] as Map;
    expect(saved['title'], {'fr': 'Bac blanc'});
    expect(saved['audience'], {'all': true});
    expect(rpc.of('notif_broadcast_preview').single, {'p_id': 41});
    expect(find.byKey(const Key('nf-preview-n')), findsOneWidget);
    expect(find.text('120 students'), findsOneWidget);

    await _tap(t, 'nf-send');
    expect(find.text('Are you sure? (120 students)'), findsOneWidget);
    await _tap(t, 'nf-confirm-yes');
    expect(rpc.of('notif_broadcast_send').single, {'p_id': 41, 'p_confirm_n': 120});
    expect(find.text('Scheduled for 120 students.'), findsOneWidget);
    expect(find.byKey(const Key('nf-preview-card')), findsNothing);
  });

  testWidgets('count_changed: shows the new N and asks again', (t) async {
    final rpc = _admin()
      ..answers['notif_broadcast_save'] = ((_) => {'ok': true, 'id': 5, 'status': 'draft'})
      ..answers['notif_broadcast_preview'] = ((_) => {
        'ok': true,
        'id': 5,
        'status': 'draft',
        'n': 100,
        'with_push': 100,
        'card_only': 0,
      })
      ..answers['notif_broadcast_send'] = ((p) => p!['p_confirm_n'] == 100
          ? {'ok': false, 'error': 'count_changed', 'n': 130}
          : {'ok': true, 'id': 5, 'status': 'scheduled', 'n': 130});
    await _pump(t, rpc);
    await _fillFr(t);
    await _tap(t, 'nf-preview');
    await _tap(t, 'nf-send');
    await _tap(t, 'nf-confirm-yes');
    expect(find.text('Are you sure? (130 students)'), findsOneWidget);
    expect(find.textContaining('number changed'), findsOneWidget);
    await _tap(t, 'nf-confirm-yes');
    expect(rpc.of('notif_broadcast_send'), [
      {'p_id': 5, 'p_confirm_n': 100},
      {'p_id': 5, 'p_confirm_n': 130},
    ]);
    expect(find.text('Scheduled for 130 students.'), findsOneWidget);
  });

  testWidgets('one_per_day: calm message, saying No sends nothing', (t) async {
    final rpc = _admin()
      ..answers['notif_broadcast_save'] = ((_) => {'ok': true, 'id': 6, 'status': 'draft'})
      ..answers['notif_broadcast_preview'] = ((_) => {
        'ok': true,
        'id': 6,
        'status': 'draft',
        'n': 9,
        'with_push': 9,
        'card_only': 0,
      })
      ..answers['notif_broadcast_send'] = ((_) => {'ok': false, 'error': 'one_per_day'});
    await _pump(t, rpc);
    await _fillFr(t);
    await _tap(t, 'nf-preview');
    await _tap(t, 'nf-send');
    await _tap(t, 'nf-confirm-no');
    expect(rpc.of('notif_broadcast_send'), isEmpty);
    await _tap(t, 'nf-send');
    await _tap(t, 'nf-confirm-yes');
    expect(find.textContaining('max 1 a day'), findsOneWidget);
  });

  testWidgets('history: status + cancel for scheduled ones', (t) async {
    var cancelled = false;
    final rpc = _admin()
      ..answers['notif_broadcast_list'] = ((_) => {
        'ok': true,
        'items': [
          {
            'id': 3,
            'title': {'fr': 'Bac blanc'},
            'audience': {'all': true},
            'status': cancelled ? 'cancelled' : 'scheduled',
            'starts_at': '2026-12-17T08:00:00Z',
            'ends_at': '2026-12-18T08:00:00Z',
            'push': true,
            'card': true,
            'confirmed_n': 120,
            'planned': 0,
            'sent': 0,
            'failed': 0,
            'opened': 0,
          },
          {
            'id': 2,
            'title': {'en': 'Old'},
            'audience': {
              'langs': ['fr'],
            },
            'status': 'done',
            'push': false,
            'card': true,
          },
        ],
      })
      ..answers['notif_broadcast_cancel'] = ((p) {
        cancelled = true;
        return {'ok': true, 'id': p!['p_id'], 'status': 'cancelled', 'pushes_stopped': 4};
      });
    await _pump(t, rpc);
    await _tap(t, 'nf-tab-history');
    expect(find.byKey(const Key('nf-history-3')), findsOneWidget);
    expect(find.byKey(const Key('nf-cancel-2')), findsNothing);
    await _tap(t, 'nf-cancel-3');
    await _tap(t, 'nf-cancel-yes');
    expect(rpc.of('notif_broadcast_cancel').single, {'p_id': 3});
    expect(find.text('Cancelled. 4 pushes stopped.'), findsOneWidget);
    expect(find.text('cancelled'), findsOneWidget);
    expect(find.byKey(const Key('nf-cancel-3')), findsNothing);
  });

  testWidgets('stats table renders (laptop width too)', (t) async {
    final rpc = _admin()
      ..answers['notif_admin_stats'] = ((_) => {
        'ok': true,
        'mode': 'shadow',
        'from': '2026-12-10',
        'days': [
          {
            'day': '2026-12-16',
            'kind': 'study',
            'planned': 1,
            'queued': 0,
            'sent': 50,
            'failed': 2,
            'skipped': 3,
            'opened': 20,
            'studied_2h': 11,
          },
          {'day': '2026-12-16', 'kind': 'broadcast', 'sent': 7, 'opened': 1},
        ],
        'phones': {
          'total': 300,
          'new_app': 40,
          'old_app': 260,
          'notifications_off': 12,
          'blocked': {'study_v3': 2},
        },
        'held': {},
      });
    await _pump(t, rpc, size: const Size(1280, 800));
    await _tap(t, 'nf-tab-stats');
    expect(rpc.of('notif_admin_stats').single, {'p_days': 7});
    expect(find.byKey(const Key('nf-stats-table')), findsOneWidget);
    expect(find.text('Studied 2h'), findsOneWidget);
    expect(find.text('Announcements'), findsOneWidget);
    expect(find.text('11'), findsOneWidget);
    expect(find.textContaining('Total 300'), findsOneWidget);
    expect(find.textContaining('study_v3 2'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('test buttons call notif_test_me with the right kind + form', (t) async {
    final rpc = _admin()
      ..answers['notif_test_me'] = ((p) => p!['p_kind'] == 'nb'
          ? {'ok': false, 'error': 'too_soon'}
          : {
              'ok': true,
              'sid': 1,
              'kind': p['p_kind'],
              'form': p['p_form'],
              'phones': 1,
              'phones_left_out': {'notifications_off': 0, 'channel_blocked': 1, 'old_app': 0},
              'mode': 'off',
              'quiet_now': 'maghrib',
            });
    await _pump(t, rpc);
    await _tap(t, 'nf-tab-tests');
    for (final e in notifTestForms.entries) {
      for (final f in e.value) {
        expect(find.byKey(Key('nf-test-${e.key}-$f')), findsOneWidget);
      }
    }
    await _tap(t, 'nf-test-study-comeback_q');
    expect(rpc.of('notif_test_me').last, {'p_kind': 'study', 'p_form': 'comeback_q'});
    final result = find.byKey(const Key('nf-test-result'));
    expect(
      t.widget<Text>(result).data,
      allOf(contains('1 phone,'), contains('Quiet time now (maghrib)'), contains('1 with this channel blocked')),
    );
    await _tap(t, 'nf-test-challenge-group');
    expect(rpc.of('notif_test_me').last, {'p_kind': 'challenge', 'p_form': 'group'});
    await _tap(t, 'nf-test-broadcast-card');
    expect(rpc.of('notif_test_me').last, {'p_kind': 'broadcast', 'p_form': 'card'});
    await _tap(t, 'nf-test-nb-nb_start');
    expect(t.widget<Text>(result).data, contains('20 seconds'));
  });
}
