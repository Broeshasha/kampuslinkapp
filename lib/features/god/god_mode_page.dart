import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/god/god_api.dart';
import '../../data/god/god_values.dart';
import '../../data/learning/learning_providers.dart' show serverStatsProvider;
import '../../data/profile/me_values.dart' show isAdmin;
import '../../ui/responsive.dart';
import 'god_switch_sheet.dart';
import 'god_widgets.dart';

/// /founder/god: FHEMT EAGLE EYE, the founder-only dashboard (guide:
/// docs/claude/EAGLE_EYE_GUIDE.md). Shown only to an admin account
/// (profiles.is_admin); every number comes from admin-only server functions
/// that refuse everybody else. Totals only, "<10" for small groups.
/// English only (a founder tool). Every card loads on its own, offline it
/// shows the last saved numbers with their date.
class GodModePage extends ConsumerWidget {
  const GodModePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = isAdmin(ref.watch(serverStatsProvider).value) || ref.watch(godCacheProvider).adminSeen;
    if (!admin) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This page is not available.', key: Key('god-not-available'))),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Eagle Eye', key: Key('god-title')),
        actions: [
          IconButton(
            key: const Key('god-refresh'),
            tooltip: 'Refresh all',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => refreshAll(ref),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => refreshAll(ref),
          child: ListView(
            padding: const EdgeInsets.all(KSpace.md),
            children: const [
              MaxWidthBox(
                maxWidth: 1100,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TodayTiles(),
                    SizedBox(height: KSpace.md),
                    GrowthCard(),
                    LearningCard(),
                    ContentCard(),
                    NotifCard(),
                    FeaturesCard(),
                    SystemCard(),
                    SwitchesCard(),
                    MorePagesCard(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void refreshAll(WidgetRef ref) {
  ref.read(godForceProvider.notifier).bump();
}

// ------------------------------------------------------------------ 1 today at a glance

class TodayTiles extends ConsumerWidget {
  const TodayTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(godTodayProvider);
    final status = systemStatus(ref);
    final m = today.value?.data ?? const <String, dynamic>{};
    Map<String, dynamic> tile(String k) => m[k] is Map ? (m[k] as Map).cast<String, dynamic>() : const {};
    final loading = today.isLoading && today.value == null;
    String v(Object? x) => loading ? '…' : countText(x);
    final d7 = tile('d7');
    final tiles = <Widget>[
      GodTile(
        key: const Key('god-tile-new'),
        label: 'New students today',
        value: v(tile('new_today')['now']),
        trend: trendOf(tile('new_today')['trend']),
        before: tile('new_today').isEmpty ? null : countText(tile('new_today')['before']),
        meaning: 'Sign-ups since midnight (vs the same time last week).',
      ),
      GodTile(
        key: const Key('god-tile-active'),
        label: 'Active today',
        value: v(tile('active_today')['now']),
        trend: trendOf(tile('active_today')['trend']),
        before: tile('active_today').isEmpty ? null : countText(tile('active_today')['before']),
        meaning: 'Did at least 1 learning action today (vs the whole same day last week).',
      ),
      GodTile(
        key: const Key('god-tile-week'),
        label: 'Active this week',
        value: v(tile('active_week')['now']),
        trend: trendOf(tile('active_week')['trend']),
        before: tile('active_week').isEmpty ? null : countText(tile('active_week')['before']),
        meaning: 'Learned at least once in the last 7 days.',
      ),
      GodTile(
        key: const Key('god-tile-d7'),
        label: 'Came back after 7 days',
        value: loading ? '…' : (d7['pct'] != null ? pctText(d7['pct']) : countText(d7['came_back'])),
        trend: trendOf(d7['trend']),
        before: d7['before_pct'] == null ? null : pctText(d7['before_pct']),
        meaning: 'Of last week\'s ${countText(d7['cohort'])} new students, how many learned this week.',
      ),
      GodTile(
        key: const Key('god-tile-status'),
        label: 'System',
        value: status == null ? '…' : levelWord(status).toUpperCase(),
        color: status == null ? null : levelColor(context, status),
        meaning: 'Worst of the health checks below. Red = read "What to do".',
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 900 ? 5 : (c.maxWidth >= 560 ? 3 : 2);
        const gap = KSpace.sm;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: gap, runSpacing: gap, children: [for (final t in tiles) SizedBox(width: w, child: t)]),
            if (today.hasError && today.value == null)
              TextButton(onPressed: () => ref.invalidate(godTodayProvider), child: const Text('Tiles: try again')),
            if (today.value?.stale == true)
              Text('Offline: tiles from ${whenText(today.value!.at)}', key: const Key('god-tiles-stale'),
                  style: TextStyle(color: context.kc.warning)),
          ],
        );
      },
    );
  }
}

/// Overall system level (null while loading). Offline = the saved database
/// facts + grey CDN facts.
Level? systemStatus(WidgetRef ref) {
  final sys = ref.watch(godSystemProvider).value;
  final cdn = ref.watch(godCdnProvider);
  if (sys == null || cdn.isLoading && !cdn.hasValue) return null;
  final checks = systemChecks(sys.data, cdn.value ?? const CdnFacts(readOk: false), DateTime.now().toUtc());
  return worst(checks.map((c) => c.level));
}

// ------------------------------------------------------------------ helpers for the daily rows

GodDays _days(GodLoad<Map<String, dynamic>> l) => GodDays.fromJson(l.data);

Widget _daysSection(
  WidgetRef ref, {
  Key? key,
  required String title,
  required String meaning,
  required Widget Function(BuildContext, GodDays) body,
}) => GodSection<GodLoad<Map<String, dynamic>>>(
  key: key,
  title: title,
  meaning: meaning,
  async: ref.watch(godDaysProvider),
  onRetry: () => ref.invalidate(godDaysProvider),
  at: (l) => l.at,
  stale: (l) => l.stale,
  body: (c, l) => body(c, _days(l)),
);

Object? _a(GodDay d, String k) => d.app[k];

String _sumApp(GodDays g, String k, {int n = 7}) => sumText(g.days.take(n).map((d) => _a(d, k)));

// ------------------------------------------------------------------ 2 growth

class GrowthCard extends ConsumerStatefulWidget {
  const GrowthCard({super.key});

  @override
  ConsumerState<GrowthCard> createState() => _GrowthCardState();
}

class _GrowthCardState extends ConsumerState<GrowthCard> {
  int _n = 30;
  final _installs = TextEditingController();
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _installs.dispose();
    super.dispose();
  }

  Future<void> _compute() async {
    final api = ref.read(godApiProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      final r = await api.refresh();
      _msg = r['ok'] == true ? 'Computed.' : (r['error'] == 'too_soon' ? 'Done less than 10 minutes ago.' : 'Not done: ${r['error']}');
      ref.invalidate(godDaysProvider);
    } catch (_) {
      _msg = 'No network.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _saveInstalls() async {
    final n = int.tryParse(_installs.text.trim());
    final api = ref.read(godApiProvider);
    if (n == null || n < 0 || api == null) {
      setState(() => _msg = 'Type a whole number.');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await api.setPlayInstalls(mondayOf(algiersNow()), n);
      _msg = r['ok'] == true ? 'Saved.' : 'Not saved: ${r['error']}';
      if (r['ok'] == true) _installs.clear();
      ref.invalidate(godDaysProvider);
    } catch (_) {
      _msg = 'No network.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _daysSection(
    ref,
    key: const Key('god-card-growth'),
    title: 'Growth',
    meaning: 'Sign-ups, active students, who comes back, which app version.',
    body: (context, g) {
      final snap = g.latestSnapshot?.snapshot ?? const {};
      final streams = <String, List<Object?>>{};
      for (final d in g.days.take(_n)) {
        final m = d['signups_by_stream'];
        if (m is Map) m.forEach((k, v) => (streams['$k'] ??= []).add(v));
      }
      final versions = snap['versions_7d'] is Map ? (snap['versions_7d'] as Map) : const {};
      final ret = snap['retention'] is List ? (snap['retention'] as List).whereType<Map>().toList() : const <Map>[];
      final installs = g.playInstalls;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SegmentedButton<int>(
                key: const Key('god-growth-range'),
                segments: const [ButtonSegment(value: 30, label: Text('30 days')), ButtonSegment(value: 90, label: Text('90 days'))],
                selected: {_n},
                onSelectionChanged: (s) => setState(() => _n = s.first),
              ),
              const Spacer(),
              TextButton(key: const Key('god-compute'), onPressed: _busy ? null : _compute, child: const Text('Compute now')),
            ],
          ),
          const SizedBox(height: KSpace.sm),
          GodBars(label: 'Sign-ups per day', points: g.series((d) => d['signups'], n: _n)),
          Text('By stream ($_n days): ${streams.isEmpty ? '—' : streams.entries.map((e) => '${e.key} ${sumText(e.value)}').join(' · ')}',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: KSpace.sm),
          GodBars(label: 'Active students per day', points: g.series((d) => d['active'], n: _n)),
          const SizedBox(height: KSpace.md),
          Text('Come back by sign-up week', style: Theme.of(context).textTheme.labelLarge),
          GodTable(
            head: const ['Week', 'New', 'D1', 'D7', 'D30'],
            rows: [
              for (final r in ret)
                ['${r['week']}', countText(r['signups']), pctText(r['d1']), pctText(r['d7']), pctText(r['d30'])],
            ],
          ),
          const SizedBox(height: KSpace.md),
          Text('App versions (last 7 days)', style: Theme.of(context).textTheme.labelLarge),
          for (final e in versions.entries) GodLine(buildName('${e.key}'), countText(e.value)),
          GodLine('Older app (1.4.0 or 1.4.1+20, they do not report)', countText(snap['older_app_7d'])),
          const SizedBox(height: KSpace.md),
          Text('Play installs (you type them, from Play Console, once a week)', style: Theme.of(context).textTheme.labelLarge),
          for (final i in installs.take(6)) GodLine('Week of ${isoDay(i.week)}', countText(i.n)),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('god-installs'),
                  controller: _installs,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: 'This week (${isoDay(mondayOf(algiersNow()))})'),
                ),
              ),
              const SizedBox(width: KSpace.sm),
              FilledButton(key: const Key('god-installs-save'), onPressed: _busy ? null : _saveInstalls, child: const Text('Save')),
            ],
          ),
          if (_msg != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_msg!)),
        ],
      );
    },
  );
}

// ------------------------------------------------------------------ 3 learning

class LearningCard extends ConsumerWidget {
  const LearningCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _daysSection(
    ref,
    key: const Key('god-card-learning'),
    title: 'Learning (brain)',
    meaning: 'Plans, success, skills that became solid, where students struggle. Plans etc. come from the new app only.',
    body: (context, g) {
      final snap = g.latestSnapshot?.snapshot ?? const {};
      final struggle = snap['struggle'] is List ? (snap['struggle'] as List).whereType<Map>() : const <Map>[];
      // solid skills per week (Monday), last 4 weeks
      final weeks = <DateTime, List<Object?>>{};
      for (final d in g.days.take(28)) {
        (weeks[mondayOf(d.day)] ??= []).add(_a(d, 'solid_total'));
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GodLine('Plans started (student-days, 7 days)', _sumApp(g, 'plan_start')),
          GodLine('Plans finished (student-days, 7 days)', _sumApp(g, 'plan_done')),
          GodLine('Placement done (7 days)', _sumApp(g, 'placement')),
          GodLine('Offline "Get ready" used (7 days)', _sumApp(g, 'offline_prep')),
          for (final e in weeks.entries) GodLine('Skills solid, week of ${isoDay(e.key)}', sumText(e.value)),
          const SizedBox(height: KSpace.sm),
          GodBars(label: 'Average success of answers (%)', points: g.series((d) => d['success_pct'], n: 30)),
          const SizedBox(height: KSpace.md),
          Text('Top 10 chapters where students struggle (30 days, 10+ students)', style: Theme.of(context).textTheme.labelLarge),
          GodTable(
            head: const ['Chapter', 'Students', 'Success'],
            rows: [
              for (final s in struggle) ['${s['module']} · ${s['chapter']}', countText(s['students']), pctText(s['success'])],
            ],
          ),
        ],
      );
    },
  );
}

// ------------------------------------------------------------------ 4 content health

class ContentCard extends ConsumerWidget {
  const ContentCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _daysSection(
    ref,
    key: const Key('god-card-content'),
    title: 'Content health',
    meaning: 'Mistake reports, the most reported items, the hardest questions, modules on V2.',
    body: (context, g) {
      final snap = g.latestSnapshot?.snapshot ?? const {};
      List<Map> l(String k) => snap[k] is List ? (snap[k] as List).whereType<Map>().toList() : const [];
      final v2 = snap['v2_live'] is Map ? snap['v2_live'] as Map : const {};
      final mods = v2['modules'] is List ? (v2['modules'] as List).join(', ') : '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GodBars(label: 'Mistake reports per day', points: g.series((d) => d['reports'], n: 30)),
          const SizedBox(height: KSpace.md),
          Text('10 most reported items (30 days)', style: Theme.of(context).textTheme.labelLarge),
          GodTable(
            head: const ['Item', 'Students', 'Reason'],
            rows: [for (final r in l('top_reported')) ['${r['kind']} ${r['item']}', countText(r['students']), '${r['reason'] ?? ''}']],
          ),
          const SizedBox(height: KSpace.md),
          Text('10 questions most often answered wrong (first try)', style: Theme.of(context).textTheme.labelLarge),
          GodTable(
            head: const ['Question', 'Students', 'Wrong'],
            rows: [for (final q in l('wrong_questions')) ['${q['module']}: ${q['question']}', countText(q['students']), pctText(q['wrong_pct'])]],
          ),
          const SizedBox(height: KSpace.md),
          GodLine('Modules live in V2', countText(v2['count'])),
          if (mods.isNotEmpty) Text(mods, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
    },
  );
}

// ------------------------------------------------------------------ 5 notifications

class NotifCard extends ConsumerWidget {
  const NotifCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _daysSection(
    ref,
    key: const Key('god-card-notif'),
    title: 'Notifications (7 days)',
    meaning: 'Per kind: sent, opened, studied within 2 hours, failed. Paused kinds. Details: Notifications page.',
    body: (context, g) {
      final snap = g.latestSnapshot?.snapshot ?? const {};
      final n = snap['notif_7d'] is Map ? (snap['notif_7d'] as Map) : const {};
      final paused = snap['paused'] is Map ? (snap['paused'] as Map) : const {};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GodTable(
            head: const ['Kind', 'Sent', 'Opened', 'Studied 2h', 'Failed'],
            rows: [
              for (final e in n.entries)
                if (e.value is Map)
                  [
                    '${e.key}',
                    countText(e.value['sent']),
                    '${countText(e.value['opened'])} ${e.value['open_pct'] == null ? '' : '(${pctText(e.value['open_pct'])})'}',
                    '${countText(e.value['studied_2h'])} ${e.value['studied_pct'] == null ? '' : '(${pctText(e.value['studied_pct'])})'}',
                    countText(e.value['failed']),
                  ],
            ],
          ),
          const SizedBox(height: KSpace.sm),
          GodLine('Held kinds (V2)', switchValueText(paused['notif_v2_held'])),
          GodLine('Paused kinds (old pushes)', switchValueText(paused['push_paused_kinds'])),
        ],
      );
    },
  );
}

// ------------------------------------------------------------------ 6 features

class FeaturesCard extends ConsumerWidget {
  const FeaturesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _daysSection(
    ref,
    key: const Key('god-card-features'),
    title: 'Features',
    meaning: 'Daily 5, Night Battle, challenges, Reels cards.',
    body: (context, g) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GodBars(label: 'Daily 5 done per day', points: g.series((d) => d['daily5'], n: 30)),
        const SizedBox(height: KSpace.sm),
        GodBars(label: 'Night Battle players per night', points: g.series((d) => d['nb_players'], n: 30)),
        const SizedBox(height: KSpace.sm),
        GodLine('Challenges sent (student-days, 7 days)', _sumApp(g, 'challenge_sent')),
        GodLine('Challenges played (student-days, 7 days)', _sumApp(g, 'challenge_played')),
        GodLine('Reels cards seen (7 days)', _sumApp(g, 'reels_cards')),
        GodLine('Students who used Reels (student-days, 7 days)', _sumApp(g, 'reels_students')),
      ],
    ),
  );
}

// ------------------------------------------------------------------ 7 system health

class SystemCard extends ConsumerWidget {
  const SystemCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cdn = ref.watch(godCdnProvider);
    return GodSection<GodLoad<Map<String, dynamic>>>(
      key: const Key('god-card-system'),
      title: 'System health',
      meaning: 'Green = fine. Amber = look again later. Red = do what the line says.',
      async: ref.watch(godSystemProvider),
      onRetry: () {
        ref.invalidate(godSystemProvider);
        ref.invalidate(godCdnProvider);
      },
      at: (l) => l.at,
      stale: (l) => l.stale,
      body: (context, l) {
        final checks = systemChecks(l.data, cdn.value ?? const CdnFacts(readOk: false), DateTime.now().toUtc());
        final alerts = l.data['alerts'] is List ? (l.data['alerts'] as List).whereType<Map>().toList() : const <Map>[];
        final t = Theme.of(context).textTheme;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (cdn.isLoading) const LinearProgressIndicator(minHeight: 2),
            for (final c in checks)
              Padding(
                key: Key('god-check-${c.key}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Icon(Icons.circle, size: 12, color: levelColor(context, c.level)),
                    ),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${c.name}: ${c.value}'),
                          if (c.todo.isNotEmpty)
                            Text('What to do: ${c.todo}', style: t.bodySmall?.copyWith(color: context.kc.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (cdn.value?.videos != null) GodLine('Videos switch (CDN file)', cdn.value!.videos!),
            ExpansionTile(
              key: const Key('god-alerts'),
              tilePadding: EdgeInsets.zero,
              title: Text('Last ${alerts.length} Telegram alerts', style: t.labelLarge),
              children: [
                for (final a in alerts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${a['day']} · ${a['key']}${a['fixed'] == true ? ' (fixed itself)' : ''}'),
                    subtitle: Text('${a['text']}'),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ 8 switches

class SwitchesCard extends ConsumerWidget {
  const SwitchesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cdn = ref.watch(godCdnProvider).value;
    final days = ref.watch(godDaysProvider).value;
    final audit = days == null ? const <Map<String, dynamic>>[] : _days(days).audit;
    return GodSection<GodLoad<Map<String, dynamic>>>(
      key: const Key('god-card-switches'),
      title: 'Switches',
      meaning: 'Every launch switch now. Tap one to change it: you see what happens and the way back first.',
      async: ref.watch(godSwitchesProvider),
      onRetry: () => ref.invalidate(godSwitchesProvider),
      at: (l) => l.at,
      stale: (l) => l.stale,
      body: (context, l) {
        final list = l.data['switches'] is List ? (l.data['switches'] as List).whereType<Map>().toList() : const <Map>[];
        final nb = l.data['nb_server_reminder'];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in list)
              if (knownSwitches.contains(s['key']))
                ListTile(
                  key: Key('god-switch-${s['key']}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(switchTexts[s['key']]?.title ?? '${s['key']}'),
                  subtitle: Text(
                    '${s['key']} = ${switchValueText(s['value'])}'
                    '${s['key'] == 'notif_v2_mode' ? ' · old NB reminder enabled = ${switchValueText(nb)}' : ''}',
                  ),
                  trailing: Icon(
                    dangerSwitches.contains(s['key']) || s['danger'] == true ? Icons.warning_amber_rounded : Icons.chevron_right_rounded,
                    color: dangerSwitches.contains(s['key']) || s['danger'] == true ? context.kc.warning : null,
                  ),
                  onTap: l.stale ? null : () => openSwitchSheet(context, ref, s.cast<String, dynamic>()),
                ),
            ListTile(
              key: const Key('god-switch-videos'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Videos (CDN file, not settable here)'),
              subtitle: Text('videos = ${cdn?.videos ?? 'unknown'} · off line: NOTIF_RUNBOOK A7b · "on" is advisor-only'),
            ),
            if (audit.isNotEmpty) ...[
              const SizedBox(height: KSpace.sm),
              Text('Last changes', style: Theme.of(context).textTheme.labelLarge),
              for (final a in audit.take(10))
                Text('${whenText(DateTime.tryParse('${a['at']}') ?? DateTime(2000))} · ${a['key']}: '
                    '${switchValueText(a['old'])} → ${switchValueText(a['new'])}',
                    style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        );
      },
    );
  }
}

Future<void> openSwitchSheet(BuildContext context, WidgetRef ref, Map<String, dynamic> s) async {
  final changed = await showFSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => GodSwitchSheet(def: s),
  );
  if (changed != null) {
    ref.invalidate(godSwitchesProvider);
    ref.invalidate(godDaysProvider);
    ref.invalidate(godSystemProvider);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(changed)));
  }
}

// ------------------------------------------------------------------ sub-pages

class MorePagesCard extends StatelessWidget {
  const MorePagesCard({super.key});

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        ListTile(
          key: const Key('god-more-journey'),
          leading: const Icon(Icons.timeline_rounded),
          title: const Text('Journey + decisions (what goes public)'),
          onTap: () => unawaited(context.push('/founder/god/journey')),
        ),
        ListTile(
          key: const Key('god-more-notifs'),
          leading: const Icon(Icons.campaign_outlined),
          title: const Text('Notifications (send, history, stats)'),
          onTap: () => unawaited(context.push('/founder/notifs')),
        ),
        ListTile(
          key: const Key('god-more-brain'),
          leading: const Icon(Icons.psychology_outlined),
          title: const Text('Brain (this phone + nightly)'),
          onTap: () => unawaited(context.push('/founder/brain')),
        ),
        ListTile(
          key: const Key('god-more-videos'),
          leading: const Icon(Icons.smart_display_outlined),
          title: const Text('Videos (this phone)'),
          onTap: () => unawaited(context.push('/founder/videos')),
        ),
      ],
    ),
  );
}
