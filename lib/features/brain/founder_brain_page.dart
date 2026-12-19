import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/skill_levels.dart';
import '../../core/config/founder.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_backup.dart';
import '../../data/brain/brain_config.dart';
import '../../data/brain/brain_home.dart' show brainHomeSwitchProvider, brainShelfRankerProvider;
import '../../data/brain/brain_nightly_view.dart';
import '../../data/brain/brain_plan_service.dart' show brainPlanServiceProvider;
import '../../data/brain/brain_providers.dart';
import '../../data/brain/brain_uploader.dart';
import '../../data/db/app_database.dart';
import '../../data/notif_v2/notif_admin.dart' show isNotifAdminProvider;

/// /founder/brain (BRAIN_V1_DESIGN.md 3.10): what the brain of THIS phone
/// knows. Founder only (the server's notification admin, or the founder's
/// account / a debug build), English only, no other student's data ever.

/// Who may open it (also the row on the Me page).
final brainInspectorAllowedProvider = Provider<bool>(
  (ref) => ref.watch(founderToolsProvider) || ref.watch(isNotifAdminProvider),
);

String _level(SkillLevel l) => switch (l) {
  SkillLevel.newSkill => 'new',
  SkillLevel.learning => 'learning',
  SkillLevel.gettingThere => 'getting there',
  SkillLevel.solid => 'solid',
};

String _eventLine(BrainEventRow e) {
  final at = DateTime.fromMillisecondsSinceEpoch(e.atMs).toIso8601String().substring(0, 19);
  final parts = [
    at,
    e.kind,
    e.source,
    if (e.itemId != null) '#${e.itemId}',
    if (e.ref != null) e.ref!,
    if (e.moduleId != null) 'm${e.moduleId}',
    if (e.skillId != null) e.skillId!,
    if (e.difficulty != null) 'd${e.difficulty}',
    if (e.correct != null) (e.correct! ? 'right' : 'wrong'),
    if (e.timeMs != null) '${(e.timeMs! / 1000).toStringAsFixed(1)}s',
    if (e.hintUsed) 'hint',
    if (e.offline) 'offline',
    e.uploaded ? 'sent' : 'waiting',
  ];
  return parts.join(' | ');
}

/// Everything the page shows, as plain text ("Copy as text").
Future<String> brainReport(WidgetRef ref) async {
  final brain = ref.read(brainProvider);
  final config = ref.read(brainSwitchProvider);
  final home = ref.read(brainHomeSwitchProvider);
  final prefs = ref.read(sharedPrefsProvider);
  final events = await brain.lastEvents(limit: 200);
  final counts = await brain.eventCounts();
  final skills = await brain.allSkills();
  final cards = await brain.cardCounts();
  final url = ref.read(brainUrlProvider);
  final b = StringBuffer()
    ..writeln('== Fhemt brain V1 (this phone only) ==')
    ..writeln('switch: ${ref.read(brainEnabledProvider) ? 'ON' : 'off'}'
        ' (server enabled ${config.enabled}, mode ${config.mode},'
        ' checked ${config.at?.toLocal().toIso8601String() ?? 'never'}'
        '${config.error == null ? '' : ', last check failed'})'
        '${ref.read(brainDevForceProvider) ? ' [DEV FORCED ON]' : ''}')
    ..writeln('home order: ${ref.read(brainShelfRankerProvider) != null ? 'brain (home_ranker on)' : 'simple rules'}'
        ' (server home_ranker ${home.homeRanker},'
        ' checked ${home.at?.toLocal().toIso8601String() ?? 'never'})')
    ..writeln('upload address: ${url.isEmpty ? 'none (KL_BRAIN_URL empty: events wait)' : 'set'}')
    ..writeln('last upload: ${prefs.getString(brainUploadAtKey) ?? 'never'} -> '
        '${prefs.getString(brainUploadResultKey) ?? '-'}')
    ..writeln('last backup: ${prefs.getString(brainBackupAtKey) ?? 'never'} -> '
        '${prefs.getString(brainBackupResultKey) ?? '-'}')
    ..writeln('restore: ${prefs.getString(brainRestoreResultKey) ?? 'not yet'}')
    ..writeln('FSRS cards: ${cards.due} due today, ${cards.total} total')
    ..writeln('events on the phone: ${counts.total} (${counts.unsent} waiting)')
    ..writeln()
    ..writeln('== Skills (${skills.length}) ==');
  if (skills.isEmpty) b.writeln('none yet (V2 questions with a skill_id)');
  for (final s in skills) {
    b.writeln('m${s.moduleId} ${s.skillId}: theta ${s.rating.theta.toStringAsFixed(3)}, '
        'n ${s.rating.n}, ${_level(s.level)}, last day ${s.rating.lastDay}');
  }
  // stage 4: the nightly brain job (SQL 173, admin accounts only; counts, no ids)
  Map<String, dynamic>? nightly;
  final rpc = ref.read(brainRpcProvider);
  if (rpc != null) {
    try {
      nightly = await rpc('brain_founder_nightly', {'p_last': 7}).timeout(const Duration(seconds: 12));
    } catch (_) {
      nightly = null; // SQL 173 not run yet / offline
    }
  }
  b
    ..writeln()
    ..writeln('== Nightly brain job (stage 4) ==');
  for (final l in nightlyReportLines(nightly)) {
    b.writeln(l);
  }
  // stage 2: today's plan and the last session's picks with their reasons
  final svc = ref.read(brainPlanServiceProvider);
  b
    ..writeln()
    ..writeln('== Today\'s plan (stage 2) ==')
    ..writeln(await svc.describe())
    ..writeln()
    ..writeln('== Last session: picks and reasons ==');
  final picks = await svc.lastPicks();
  if (picks.isEmpty) b.writeln('none yet');
  for (final p in picks) {
    if (p is! Map) continue;
    b.writeln('${p['item']} | ${p['kind']} | ${p['skill'] ?? '-'} | ${p['group']} | ${p['reason']}'
        ' | p ${p['p'] ?? '-'} | bac ${p['bac_weight'] ?? '-'}${p['hint'] == true ? ' | hint first' : ''}');
  }
  b
    ..writeln()
    ..writeln('== Last ${events.length} events (newest first) ==');
  for (final e in events) {
    b.writeln(_eventLine(e));
  }
  return b.toString();
}

class FounderBrainPage extends ConsumerStatefulWidget {
  const FounderBrainPage({super.key});

  @override
  ConsumerState<FounderBrainPage> createState() => _FounderBrainPageState();
}

class _FounderBrainPageState extends ConsumerState<FounderBrainPage> {
  Future<String>? _report;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() => setState(() => _report = brainReport(ref));

  Future<void> _runNow() async {
    setState(() => _running = true);
    await ref.read(brainSwitchProvider.notifier).refresh(force: true);
    await ref.read(brainRunnerProvider).tick(background: true);
    if (!mounted) return;
    setState(() => _running = false);
    _reload();
  }

  Future<void> _copy() async {
    final text = await brainReport(ref);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied')));
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(brainInspectorAllowedProvider)) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('This page is not available.', key: Key('brain-not-available'))),
      );
    }
    ref.watch(brainEnabledProvider); // switch changes redraw
    return Scaffold(
      appBar: AppBar(
        title: const Text('Brain (founder)'),
        actions: [
          IconButton(
            key: const Key('brain-refresh'),
            tooltip: 'Reload',
            onPressed: _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(KSpace.lg),
        children: [
          Wrap(
            spacing: KSpace.sm,
            runSpacing: KSpace.sm,
            children: [
              FilledButton.icon(
                key: const Key('brain-copy'),
                onPressed: _copy,
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copy as text'),
              ),
              OutlinedButton.icon(
                key: const Key('brain-run'),
                onPressed: _running ? null : _runNow,
                icon: const Icon(Icons.sync_rounded),
                label: Text(_running ? 'Running...' : 'Check switch + send now'),
              ),
            ],
          ),
          if (kDebugMode)
            SwitchListTile(
              key: const Key('brain-dev-force'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Dev: force the brain on (debug build only)'),
              value: ref.watch(brainDevForceProvider),
              onChanged: (v) async {
                await ref.read(brainDevForceProvider.notifier).set(v);
                _reload();
              },
            ),
          const SizedBox(height: KSpace.md),
          FutureBuilder<String>(
            future: _report,
            builder: (context, snap) => snap.hasData
                ? SelectableText(
                    snap.data!,
                    key: const Key('brain-report'),
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }
}
