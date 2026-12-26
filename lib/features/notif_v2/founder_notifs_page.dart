import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/notif_v2/notif_admin.dart';
import '../../data/profile/offers.dart' show BacStream, onboardingOffersProvider;
import '../../ui/responsive.dart';

/// /founder/notifs (NOTIF_V2_DECISIONS.md section C): compose an
/// announcement (ar / fr / en, audience, start + end, preview, "Are you
/// sure? (N students)", send), history (+ cancel), stats per day x kind,
/// one test button per kind / form. Shown ONLY when the server says
/// admin = true (notif_admin_whoami); every function checks again on the
/// server. A tool for the founder: English only. No student data (counts only).
class FounderNotifsPage extends ConsumerWidget {
  const FounderNotifsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = ref.watch(notifAdminProvider);
    return who.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator(key: Key('nf-loading'))),
      ),
      error: (_, _) => const _NotAvailable(failed: true),
      data: (w) => w.admin ? _AdminPage(mode: w.mode) : _NotAvailable(failed: w.failed),
    );
  }
}

/// A calm page for everybody else (and nothing more).
class _NotAvailable extends ConsumerWidget {
  const _NotAvailable({required this.failed});

  final bool failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('This page is not available.', key: Key('nf-not-available')),
            if (failed) ...[
              const SizedBox(height: KSpace.md),
              TextButton(
                key: const Key('nf-retry'),
                onPressed: () => ref.invalidate(notifAdminProvider),
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _AdminPage extends StatelessWidget {
  const _AdminPage({this.mode});

  final String? mode;

  @override
  Widget build(BuildContext context) {
    final compact = sizeClassOf(context).isCompact;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            mode == null ? 'Notifications (founder)' : 'Notifications (founder) · mode: $mode',
            key: const Key('nf-title'),
          ),
          bottom: TabBar(
            isScrollable: compact,
            tabs: const [
              Tab(key: Key('nf-tab-compose'), text: 'Compose'),
              Tab(key: Key('nf-tab-history'), text: 'History'),
              Tab(key: Key('nf-tab-stats'), text: 'Stats'),
              Tab(key: Key('nf-tab-tests'), text: 'Tests'),
            ],
          ),
        ),
        body: const SafeArea(child: TabBarView(children: [_ComposeTab(), _HistoryTab(), _StatsTab(), _TestsTab()])),
      ),
    );
  }
}

// ------------------------------------------------------------------ helpers

String _two(int n) => n.toString().padLeft(2, '0');

/// Local time, "2026-12-16 20:30".
String fmtWhen(DateTime d) {
  final l = d.toLocal();
  return '${l.year}-${_two(l.month)}-${_two(l.day)} ${_two(l.hour)}:${_two(l.minute)}';
}

String _fmtIso(Object? iso) {
  final d = iso is String ? DateTime.tryParse(iso) : null;
  return d == null ? '-' : fmtWhen(d);
}

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

const _kindNames = {
  'study': 'Study',
  'channels': 'Channels',
  'nb': 'Night Battle',
  'challenge': 'Challenges',
  'broadcast': 'Announcements',
};

const _langNames = {'ar': 'Arabic', 'fr': 'French', 'en': 'English'};

String _audienceText(Object? a) {
  if (a is! Map) return '-';
  if (a['streams'] is List) return 'Streams: ${(a['streams'] as List).join(', ').toUpperCase()}';
  if (a['langs'] is List) return 'Languages: ${(a['langs'] as List).join(', ').toUpperCase()}';
  return 'All students';
}

void _snack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

const _offline = 'No connection. Nothing changed. Try again.';

Widget _page(Widget child, {double maxWidth = KResponsive.form}) => ResponsivePage(maxWidth: maxWidth, child: child);

// ------------------------------------------------------------------ compose

class _ComposeTab extends ConsumerStatefulWidget {
  const _ComposeTab();

  @override
  ConsumerState<_ComposeTab> createState() => _ComposeTabState();
}

class _ComposeTabState extends ConsumerState<_ComposeTab> with AutomaticKeepAliveClientMixin {
  final _title = {for (final l in notifAdminLangs) l: TextEditingController()};
  final _body = {for (final l in notifAdminLangs) l: TextEditingController()};
  final _route = TextEditingController();
  String _audience = 'all';
  final _picks = <String>{};
  late DateTime _start;
  late DateTime _end;
  bool _push = true;
  bool _card = true;

  int? _draftId;
  Map<String, dynamic>? _preview;
  String? _error;
  bool _busy = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _resetTimes();
  }

  void _resetTimes() {
    final now = DateTime.now();
    // the next 5 minutes, then 24 h
    final m = (now.minute ~/ 5 + 1) * 5;
    _start = DateTime(now.year, now.month, now.day, now.hour).add(Duration(minutes: m));
    _end = _start.add(const Duration(hours: 24));
  }

  @override
  void dispose() {
    for (final c in [..._title.values, ..._body.values, _route]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Any change: the old preview (and its N) is no longer true.
  void _changed() {
    if (_preview != null || _error != null) {
      setState(() {
        _preview = null;
        _error = null;
      });
    }
  }

  Map<String, String> _texts(Map<String, TextEditingController> m) => {for (final e in m.entries) e.key: e.value.text};

  Future<DateTime?> _pick(DateTime initial) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 60)),
    );
    if (d == null || !mounted) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Future<void> _doPreview() async {
    final api = ref.read(notifAdminApiProvider);
    final err = validateBroadcast(
      title: _texts(_title),
      body: _texts(_body),
      route: _route.text,
      audience: _audience,
      picks: _picks,
      startsAt: _start,
      endsAt: _end,
      now: DateTime.now(),
    );
    if (err != null || api == null) {
      setState(() => _error = err ?? _offline);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      Map<String, dynamic> payload(int? id) => broadcastPayload(
        id: id,
        title: _texts(_title),
        body: _texts(_body),
        route: _route.text,
        audience: _audience,
        picks: _picks,
        startsAt: _start,
        endsAt: _end,
        push: _push,
        card: _card,
      );
      var s = await api.save(payload(_draftId));
      // the old draft was cancelled / sent elsewhere: save a new one
      if (s['ok'] != true && s['error'] == 'not_a_draft' && _draftId != null) {
        s = await api.save(payload(null));
      }
      if (s['ok'] != true) {
        if (mounted) setState(() => _error = notifAdminError(s));
        return;
      }
      _draftId = _int(s['id']);
      final p = await api.preview(_draftId!);
      if (!mounted) return;
      setState(() => p['ok'] == true ? _preview = p : _error = notifAdminError(p));
    } catch (_) {
      if (mounted) setState(() => _error = _offline);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(int n, String? note) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Are you sure? ($n students)', key: const Key('nf-confirm-title')),
        content: Text(
          [
            ?note,
            'Starts ${fmtWhen(_start)}, ends ${fmtWhen(_end)}. ${_audienceText(_audience == 'all' ? const {'all': true} : {_audience: _picks.toList()})}.',
            if (_push) 'Push (inside the 2-a-day budget) + Home card.' else 'Home card only, no push.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            key: const Key('nf-confirm-no'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('No'),
          ),
          FilledButton(
            key: const Key('nf-confirm-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Yes, send to $n'),
          ),
        ],
      ),
    );
    return yes == true;
  }

  Future<void> _send() async {
    final api = ref.read(notifAdminApiProvider);
    final id = _draftId;
    if (api == null || id == null || _preview == null) return;
    var n = _int(_preview!['n']);
    String? note;
    while (mounted) {
      if (!await _confirm(n, note)) return;
      setState(() => _busy = true);
      Map<String, dynamic> r;
      try {
        r = await api.send(id, n);
      } catch (_) {
        if (mounted) setState(() => _error = _offline);
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted) return;
      if (r['ok'] == true) {
        _snack(context, 'Scheduled for ${_int(r['n'])} students.');
        ref.invalidate(_historyProvider);
        setState(() {
          for (final c in [..._title.values, ..._body.values, _route]) {
            c.clear();
          }
          _draftId = null;
          _preview = null;
          _error = null;
          _audience = 'all';
          _picks.clear();
          _push = _card = true;
          _resetTimes();
        });
        return;
      }
      if (r['error'] == 'count_changed') {
        // the number moved since the preview: show the new N, ask again
        n = _int(r['n']);
        note = 'The number changed since the preview: it is now $n students.';
        setState(() => _preview = {..._preview!, 'n': n});
        continue;
      }
      setState(() => _error = notifAdminError(r));
      return;
    }
  }

  Widget _langBlock(String l) {
    final rtl = l == 'ar';
    final dir = rtl ? TextDirection.rtl : TextDirection.ltr;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_langNames[l]!, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: KSpace.xs),
          TextField(
            key: Key('nf-title-$l'),
            controller: _title[l],
            textDirection: dir,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
            onChanged: (_) => _changed(),
          ),
          TextField(
            key: Key('nf-body-$l'),
            controller: _body[l],
            textDirection: dir,
            maxLength: 140,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Text', border: OutlineInputBorder()),
            onChanged: (_) => _changed(),
          ),
        ],
      ),
    );
  }

  Widget _timeRow(String label, DateTime value, Key key, ValueChanged<DateTime> set) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(fmtWhen(value), key: Key('$key-value')),
    trailing: TextButton(
      key: key,
      onPressed: _busy
          ? null
          : () async {
              final d = await _pick(value);
              if (d != null && mounted) {
                set(d);
                _changed();
                setState(() {});
              }
            },
      child: const Text('Change'),
    ),
  );

  Widget _previewCard() {
    final p = _preview!;
    final byLang = (p['by_lang'] as Map?) ?? const {};
    final byStream = (p['by_stream'] as Map?) ?? const {};
    final theme = Theme.of(context);
    return Card(
      key: const Key('nf-preview-card'),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${_int(p['n'])} students', style: theme.textTheme.titleLarge, key: const Key('nf-preview-n')),
            Text('${_int(p['with_push'])} get a push, ${_int(p['card_only'])} card only'),
            if (byLang.isNotEmpty) Text('By language: ${byLang.entries.map((e) => '${e.key} ${e.value}').join(', ')}'),
            if (byStream.isNotEmpty)
              Text('By stream: ${byStream.entries.map((e) => '${e.key} ${e.value}').join(', ')}'),
            const SizedBox(height: KSpace.md),
            Text('How it looks', style: theme.textTheme.titleSmall),
            for (final l in notifAdminLangs)
              if (_title[l]!.text.trim().isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: KSpace.sm),
                  padding: const EdgeInsets.all(KSpace.md),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(KRadius.chip),
                  ),
                  child: Directionality(
                    textDirection: l == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Fhemt · ${l.toUpperCase()}', style: theme.textTheme.labelSmall),
                        Text(_title[l]!.text.trim(), style: theme.textTheme.titleSmall),
                        Text(_body[l]!.text.trim()),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: KSpace.lg),
            FilledButton.icon(
              key: const Key('nf-send'),
              onPressed: _busy ? null : _send,
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send…'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final picksFrom = _audience == 'streams'
        ? switch (ref.watch(onboardingOffersProvider).value?.bacStreams) {
            final List<BacStream> l when l.isNotEmpty => [for (final b in l) b.code.toLowerCase()],
            _ => notifAdminStreams,
          }
        : notifAdminLangs;
    return _page(
      ListView(
        key: const Key('nf-compose-list'),
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          const Text(
            'Fill one, two or all three languages (title max 50, text max 140). '
            'Never names. Students get their own language when it is filled.',
          ),
          const SizedBox(height: KSpace.lg),
          for (final l in notifAdminLangs) _langBlock(l),
          TextField(
            key: const Key('nf-route'),
            controller: _route,
            decoration: const InputDecoration(
              labelText: 'Opens (optional, e.g. /daily5)',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => _changed(),
          ),
          const SizedBox(height: KSpace.lg),
          Text('Audience', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: KSpace.sm),
          SegmentedButton<String>(
            key: const Key('nf-audience'),
            segments: const [
              ButtonSegment(
                value: 'all',
                label: Text('All', key: Key('nf-aud-all')),
              ),
              ButtonSegment(
                value: 'streams',
                label: Text('Streams', key: Key('nf-aud-streams')),
              ),
              ButtonSegment(
                value: 'langs',
                label: Text('Language', key: Key('nf-aud-langs')),
              ),
            ],
            selected: {_audience},
            onSelectionChanged: (s) {
              setState(() {
                _audience = s.first;
                _picks.clear();
              });
              _changed();
            },
          ),
          if (_audience != 'all') ...[
            const SizedBox(height: KSpace.sm),
            Wrap(
              spacing: KSpace.sm,
              children: [
                for (final x in picksFrom)
                  FilterChip(
                    key: Key('nf-pick-$x'),
                    label: Text(x.toUpperCase()),
                    selected: _picks.contains(x),
                    onSelected: (on) {
                      setState(() => on ? _picks.add(x) : _picks.remove(x));
                      _changed();
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: KSpace.md),
          _timeRow('Start', _start, const Key('nf-start'), (d) => _start = d),
          _timeRow('End (max 14 days later)', _end, const Key('nf-end'), (d) => _end = d),
          SwitchListTile(
            key: const Key('nf-push'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Push notification'),
            subtitle: const Text('Max 1 push announcement a day; inside the 2-a-day budget'),
            value: _push,
            onChanged: (v) {
              setState(() => _push = v);
              _changed();
            },
          ),
          SwitchListTile(
            key: const Key('nf-card'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Card on Home'),
            value: _card,
            onChanged: (v) {
              setState(() => _card = v);
              _changed();
            },
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
              child: Text(
                _error!,
                key: const Key('nf-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: KSpace.sm),
          OutlinedButton.icon(
            key: const Key('nf-preview'),
            onPressed: _busy ? null : _doPreview,
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('Preview (count students)'),
          ),
          if (_preview != null) ...[const SizedBox(height: KSpace.lg), _previewCard()],
          const SizedBox(height: KSpace.xl),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ history

final _historyProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final api = ref.watch(notifAdminApiProvider);
  if (api == null) return const {'ok': false, 'error': 'offline'};
  try {
    return await api.list();
  } catch (_) {
    return const {'ok': false, 'error': 'offline'};
  }
});

final _statsProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final api = ref.watch(notifAdminApiProvider);
  if (api == null) return const {'ok': false, 'error': 'offline'};
  try {
    return await api.stats(days: 7);
  } catch (_) {
    return const {'ok': false, 'error': 'offline'};
  }
});

/// Shared frame of History + Stats: spinner, error + retry, refresh.
Widget _loaded(AsyncValue<Map<String, dynamic>> v, VoidCallback retry, Widget Function(Map<String, dynamic>) ok) {
  final r = v.value;
  if (r == null) return const Center(child: CircularProgressIndicator());
  if (r['ok'] != true) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(r['error'] == 'offline' ? 'No connection.' : notifAdminError(r)),
          TextButton(onPressed: retry, child: const Text('Try again')),
        ],
      ),
    );
  }
  return ok(r);
}

class _HistoryTab extends ConsumerWidget {
  const _HistoryTab();

  Future<void> _cancel(BuildContext context, WidgetRef ref, int id) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this announcement?'),
        content: const Text('Planned pushes stop; the Home card goes away within 5 minutes.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('No')),
          FilledButton(
            key: const Key('nf-cancel-yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Yes, cancel it'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final api = ref.read(notifAdminApiProvider);
    if (api == null) return;
    try {
      final r = await api.cancel(id);
      if (!context.mounted) return;
      _snack(context, r['ok'] == true ? 'Cancelled. ${_int(r['pushes_stopped'])} pushes stopped.' : notifAdminError(r));
    } catch (_) {
      if (context.mounted) _snack(context, _offline);
    }
    ref.invalidate(_historyProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(_historyProvider);
    return _page(
      _loaded(v, () => ref.invalidate(_historyProvider), (r) {
        final items = [for (final i in (r['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
        return RefreshIndicator(
          onRefresh: () => ref.refresh(_historyProvider.future),
          child: ListView(
            key: const Key('nf-history-list'),
            padding: const EdgeInsets.all(KSpace.lg),
            children: [
              if (items.isEmpty) const Text('No announcements yet.', key: Key('nf-history-empty')),
              for (final i in items) _HistoryItem(item: i, onCancel: () => _cancel(context, ref, _int(i['id']))),
            ],
          ),
        );
      }),
      maxWidth: KResponsive.wide,
    );
  }
}

class _HistoryItem extends StatelessWidget {
  const _HistoryItem({required this.item, required this.onCancel});

  final Map<String, dynamic> item;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final id = _int(item['id']);
    final status = '${item['status'] ?? '-'}';
    final t = (item['title'] as Map?) ?? const {};
    final title = t['en'] ?? t['fr'] ?? t['ar'] ?? '(no title)';
    final cancellable = status == 'scheduled' || status == 'sending';
    final theme = Theme.of(context);
    return Card(
      key: Key('nf-history-$id'),
      child: Padding(
        padding: const EdgeInsets.all(KSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('#$id  $title', style: theme.textTheme.titleSmall)),
                Chip(label: Text(status, key: Key('nf-status-$id'))),
              ],
            ),
            Text('${_fmtIso(item['starts_at'])} → ${_fmtIso(item['ends_at'])}'),
            Text(
              '${_audienceText(item['audience'])} · ${item['push'] == true ? 'push + ' : ''}'
              '${item['card'] == true ? 'card' : 'no card'}',
            ),
            Text(
              'Confirmed ${item['confirmed_n'] ?? '-'} · planned ${_int(item['planned'])} · '
              'sent ${_int(item['sent'])} · failed ${_int(item['failed'])} · opened ${_int(item['opened'])}',
            ),
            if (cancellable)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  key: Key('nf-cancel-$id'),
                  onPressed: onCancel,
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ stats

class _StatsTab extends ConsumerWidget {
  const _StatsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(_statsProvider);
    return _page(
      _loaded(v, () => ref.invalidate(_statsProvider), (r) {
        final days = [for (final d in (r['days'] as List? ?? const [])) Map<String, dynamic>.from(d as Map)];
        final phones = Map<String, dynamic>.from((r['phones'] as Map?) ?? const {});
        final blocked = (phones['blocked'] as Map?) ?? const {};
        final held = r['held'];
        const cols = ['planned', 'queued', 'sent', 'failed', 'skipped', 'opened', 'studied_2h'];
        final theme = Theme.of(context);
        return RefreshIndicator(
          onRefresh: () => ref.refresh(_statsProvider.future),
          child: ListView(
            key: const Key('nf-stats-list'),
            padding: const EdgeInsets.all(KSpace.lg),
            children: [
              Text('Mode: ${r['mode'] ?? '-'} · last 7 days (from ${r['from'] ?? '-'}), test pushes not counted'),
              const SizedBox(height: KSpace.md),
              if (days.isEmpty)
                const Text('Nothing planned or sent in these 7 days.', key: Key('nf-stats-empty'))
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    key: const Key('nf-stats-table'),
                    columnSpacing: KSpace.lg,
                    headingRowHeight: 40,
                    dataRowMinHeight: 36,
                    dataRowMaxHeight: 40,
                    columns: [
                      const DataColumn(label: Text('Day')),
                      const DataColumn(label: Text('Kind')),
                      for (final c in cols)
                        DataColumn(
                          numeric: true,
                          label: Text(c == 'studied_2h' ? 'Studied 2h' : '${c[0].toUpperCase()}${c.substring(1)}'),
                        ),
                    ],
                    rows: [
                      for (final d in days)
                        DataRow(
                          cells: [
                            DataCell(Text('${d['day']}')),
                            DataCell(Text(_kindNames[d['kind']] ?? '${d['kind']}')),
                            for (final c in cols) DataCell(Text('${_int(d[c])}')),
                          ],
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: KSpace.xl),
              Text('Phones (push tokens)', style: theme.textTheme.titleSmall),
              const SizedBox(height: KSpace.sm),
              Text(
                'Total ${_int(phones['total'])} · new app ${_int(phones['new_app'])} · old app (1.4.0) '
                '${_int(phones['old_app'])} · notifications off ${_int(phones['notifications_off'])}',
                key: const Key('nf-phones'),
              ),
              if (blocked.isNotEmpty)
                Text('Channel blocked: ${blocked.entries.map((e) => '${e.key} ${e.value}').join(', ')}'),
              if (held is Map && held.isNotEmpty) ...[
                const SizedBox(height: KSpace.md),
                Text('Held: ${held.entries.map((e) => '${e.key} ${e.value}').join(', ')}'),
              ],
            ],
          ),
        );
      }),
      maxWidth: KResponsive.wide,
    );
  }
}

// ------------------------------------------------------------------ tests

class _TestsTab extends ConsumerStatefulWidget {
  const _TestsTab();

  @override
  ConsumerState<_TestsTab> createState() => _TestsTabState();
}

class _TestsTabState extends ConsumerState<_TestsTab> {
  String? _result;
  bool _busy = false;

  static String testResult(Map<String, dynamic> r) {
    if (r['ok'] != true) return notifAdminError(r);
    final phones = _int(r['phones']);
    final out = <String>[
      phones == 0
          ? 'Queued (${r['kind']} / ${r['form']}), but no phone can get it: open the new app with notifications allowed.'
          : 'Queued (${r['kind']} / ${r['form']}): arrives within 5 minutes on $phones phone${phones == 1 ? '' : 's'}, with the chime.',
    ];
    final left = (r['phones_left_out'] as Map?) ?? const {};
    final parts = [
      if (_int(left['notifications_off']) > 0) '${_int(left['notifications_off'])} with notifications off',
      if (_int(left['channel_blocked']) > 0) '${_int(left['channel_blocked'])} with this channel blocked',
      if (_int(left['old_app']) > 0) '${_int(left['old_app'])} on the old app',
    ];
    if (parts.isNotEmpty) out.add('Left out: ${parts.join(', ')}.');
    final q = r['quiet_now'];
    if (q != null && '$q'.isNotEmpty) out.add('Quiet time now ($q): tests still go out, students get nothing.');
    if (r['mode'] != null) out.add('Mode: ${r['mode']}.');
    return out.join('\n');
  }

  Future<void> _test(String kind, String form) async {
    final api = ref.read(notifAdminApiProvider);
    if (api == null) {
      setState(() => _result = _offline);
      return;
    }
    setState(() => _busy = true);
    String text;
    try {
      text = testResult(await api.testMe(kind, form));
    } catch (_) {
      text = _offline;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _result = text;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _page(
      ListView(
        key: const Key('nf-tests-list'),
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          const Text(
            'One "Test:" notification to YOUR phones only, at the next 5-minute run, in any mode and '
            'at any time, on the real channel of the kind with the Fhemt chime. Never counted for students.',
          ),
          if (_result != null)
            Card(
              margin: const EdgeInsets.symmetric(vertical: KSpace.md),
              child: Padding(
                padding: const EdgeInsets.all(KSpace.md),
                child: Text(_result!, key: const Key('nf-test-result')),
              ),
            ),
          for (final e in notifTestForms.entries) ...[
            const SizedBox(height: KSpace.md),
            Text(_kindNames[e.key]!, style: theme.textTheme.titleSmall),
            const SizedBox(height: KSpace.xs),
            Wrap(
              spacing: KSpace.sm,
              runSpacing: KSpace.sm,
              children: [
                for (final f in e.value)
                  OutlinedButton(
                    key: Key('nf-test-${e.key}-$f'),
                    onPressed: _busy ? null : () => _test(e.key, f),
                    child: Text(f),
                  ),
              ],
            ),
          ],
          const SizedBox(height: KSpace.xl),
        ],
      ),
    );
  }
}
