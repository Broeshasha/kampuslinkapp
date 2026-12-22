import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/god/god_api.dart';
import '../../data/god/god_values.dart';
import '../../ui/responsive.dart';
import 'god_widgets.dart';

/// /founder/god/journey (Eagle Eye phase 1.5): "Building Fhemt" in public +
/// the decision log. ONLY the items ticked "public" here ever leave God
/// mode (through the marketing agent, with the journey key). Admin only.
class GodJourneyPage extends ConsumerWidget {
  const GodJourneyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(godJourneyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Journey + decisions', key: Key('gj-title'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(KSpace.md),
          children: [
            MaxWidthBox(
              maxWidth: 900,
              child: GodSection<GodLoad<Map<String, dynamic>>>(
                title: 'Build in public',
                meaning: 'Only what you tick "public" leaves Eagle Eye (weekly totals, "<10" for small groups). Off = nothing leaves.',
                async: async,
                onRetry: () => ref.invalidate(godJourneyProvider),
                at: (l) => l.at,
                stale: (l) => l.stale,
                body: (context, l) => JourneyBody(data: l.data, readOnly: l.stale),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

List<Map<String, dynamic>> _maps(Object? v) =>
    v is List ? [for (final e in v) if (e is Map) e.cast<String, dynamic>()] : const [];

class JourneyBody extends ConsumerStatefulWidget {
  const JourneyBody({super.key, required this.data, this.readOnly = false});

  final Map<String, dynamic> data;
  final bool readOnly;

  @override
  ConsumerState<JourneyBody> createState() => _JourneyBodyState();
}

class _JourneyBodyState extends ConsumerState<JourneyBody> {
  final _key = TextEditingController();
  final _chat = TextEditingController();
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _key.dispose();
    _chat.dispose();
    super.dispose();
  }

  Future<void> _do(Future<Map<String, dynamic>> Function(GodApi api) f, String okText) async {
    final api = ref.read(godApiProvider);
    if (api == null || _busy) return;
    setState(() => _busy = true);
    try {
      final r = await f(api);
      _msg = r['ok'] == true ? okText : 'Not saved: ${r['error'] ?? 'refused'}';
      if (r['ok'] == true) ref.invalidate(godJourneyProvider);
    } catch (_) {
      _msg = 'No network. Nothing saved.';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final t = Theme.of(context).textTheme;
    final items = _maps(d['items']);
    final week = d['last_week'] is Map ? (d['last_week'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
    final nums = week['numbers'] is Map ? (week['numbers'] as Map) : const {};
    final ro = widget.readOnly || _busy;
    final numberItems = items.where((i) => i['kind'] == 'number').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('gj-enabled'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Journey feed on'),
          subtitle: Text(d['has_key'] == true ? 'Key set' : 'No key yet: type it below first'),
          value: d['enabled'] == true,
          onChanged: ro ? null : (v) => _do((a) => a.journeySet('enabled', v), v ? 'Journey on.' : 'Journey off: nothing leaves.'),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('gj-key'),
                controller: _key,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Journey key', helperText: 'Same as JOURNEY_KEY in GitHub. 24+ characters.'),
              ),
            ),
            TextButton(
              onPressed: ro ? null : () {
                final k = _key.text.trim();
                if (k.length < 24) return setState(() => _msg = 'The key needs 24 or more characters.');
                _key.clear();
                _do((a) => a.journeySet('key', k), 'Key saved (only a scrambled copy is kept).');
              },
              child: const Text('Save'),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('gj-chat'),
                controller: _chat,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Your Telegram chat id${d['has_chat'] == true ? ' (set)' : ''}',
                  helperText: 'Same as FOUNDER_CHAT_ID. Only its presses count.',
                ),
              ),
            ),
            TextButton(
              onPressed: ro ? null : () {
                final n = int.tryParse(_chat.text.trim());
                if (n == null) return setState(() => _msg = 'Type the number only.');
                _chat.clear();
                _do((a) => a.journeySet('founder_chat_id', n), 'Chat id saved.');
              },
              child: const Text('Save'),
            ),
          ],
        ),
        if (_msg != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_msg!, key: const Key('gj-msg'))),
        const SizedBox(height: KSpace.md),
        Text('Public ticks${week['week_start'] == null ? '' : ' (last week ${week['week_start']})'}', style: t.labelLarge),
        for (final i in items)
          SwitchListTile(
            key: Key('gj-tick-${i['id']}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('${i['label']}'),
            subtitle: i['kind'] == 'number'
                ? Text('last week: ${nums.containsKey(i['id']) ? '${countText(nums[i['id']])}${i['unit'] ?? ''}' : '—'}')
                : const Text('a list (dated)'),
            value: i['public'] == true,
            onChanged: ro ? null : (v) => _do((a) => a.journeySet('tick:${i['id']}', v), v ? 'Public.' : 'Private again.'),
          ),
        const SizedBox(height: KSpace.md),
        Text('Milestones (reached when a finished week gets there)', style: t.labelLarge),
        for (final m in _maps(d['milestones']))
          ListTile(
            key: Key('gj-milestone-${m['id']}'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text('${m['title']}'),
            subtitle: Text('${m['metric']} ≥ ${m['threshold']} · ${m['reached_on'] == null ? 'not yet' : 'reached ${m['reached_on']}'}'),
            trailing: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close_rounded),
              onPressed: ro ? null : () => _do((a) => a.milestoneSave(id: (m['id'] as num).toInt()), 'Removed.'),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const Key('gj-milestone-add'),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Add a milestone'),
            onPressed: ro || numberItems.isEmpty ? null : () => _addMilestone(context, numberItems),
          ),
        ),
        const SizedBox(height: KSpace.md),
        Row(
          children: [
            Expanded(child: Text('Decision log', style: t.labelLarge)),
            TextButton.icon(
              key: const Key('gj-decision-add'),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New'),
              onPressed: ro ? null : () => _editDecision(context, const {}, numberItems),
            ),
          ],
        ),
        for (final x in _maps(d['decisions']))
          Card(
            key: Key('gj-decision-${x['id']}'),
            margin: const EdgeInsets.only(bottom: KSpace.sm),
            child: ListTile(
              title: Text('${x['question']}'),
              subtitle: Text(_decisionLine(x)),
              trailing: Icon(x['public'] == true ? Icons.public_rounded : Icons.lock_outline_rounded,
                  color: x['public'] == true ? context.kc.success : context.kc.textSecondary),
              onTap: ro ? null : () => _editDecision(context, x, numberItems),
            ),
          ),
      ],
    );
  }

  Future<void> _addMilestone(BuildContext context, List<Map<String, dynamic>> metrics) async {
    var metric = '${metrics.first['id']}';
    final n = TextEditingController(), title = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('New milestone'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<String>(
                isExpanded: true,
                value: metric,
                items: [for (final m in metrics) DropdownMenuItem(value: '${m['id']}', child: Text('${m['label']}'))],
                onChanged: (v) => set(() => metric = v ?? metric),
              ),
              TextField(controller: n, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Reached at (number)')),
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Title (public if ticked)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final th = int.tryParse(n.text.trim());
    if (ok == true && th != null) {
      await _do((a) => a.milestoneSave(metric: metric, threshold: th, title: title.text.trim()), 'Milestone added.');
    }
    n.dispose();
    title.dispose();
  }

  Future<void> _editDecision(BuildContext context, Map<String, dynamic> x, List<Map<String, dynamic>> metrics) async {
    final p = await showFSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DecisionSheet(decision: x, metrics: metrics),
    );
    if (p != null) await _do((a) => a.decisionSave(p), 'Decision saved.');
  }
}

String _decisionLine(Map<String, dynamic> x) {
  final opts = x['options'] is List ? (x['options'] as List).map((e) => '$e').toList() : const <String>[];
  final c = x['choice'];
  final chosen = c is num && c >= 0 && c < opts.length ? 'chose "${opts[c.toInt()]}"' : 'not answered (${opts.join(' / ')})';
  final src = x['source'] == 'ai' ? 'Monday question' : 'yours';
  return [
    '${x['week'] ?? ''} · $src · $chosen',
    if ((x['why'] ?? '') != '') 'why: ${x['why']}',
    if ((x['outcome'] ?? '') != '') 'what happened: ${x['outcome']}',
  ].join('\n');
}

/// Edit one decision (or write a new one): choice, why, the metric to check
/// later, what happened, public.
class DecisionSheet extends StatefulWidget {
  const DecisionSheet({super.key, required this.decision, required this.metrics});

  final Map<String, dynamic> decision;
  final List<Map<String, dynamic>> metrics;

  @override
  State<DecisionSheet> createState() => _DecisionSheetState();
}

class _DecisionSheetState extends State<DecisionSheet> {
  late final _q = TextEditingController(text: '${widget.decision['question'] ?? ''}');
  late final _opts = TextEditingController(
    text: widget.decision['options'] is List ? (widget.decision['options'] as List).join('\n') : '',
  );
  late final _why = TextEditingController(text: '${widget.decision['why'] ?? ''}');
  late final _out = TextEditingController(text: '${widget.decision['outcome'] ?? ''}');
  late int? _choice = (widget.decision['choice'] as num?)?.toInt();
  late String? _metric = widget.decision['metric'] as String?;
  late bool _public = widget.decision['public'] == true;

  bool get _isNew => widget.decision['id'] == null;

  @override
  void dispose() {
    for (final c in [_q, _opts, _why, _out]) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> get _options => _opts.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty).take(3).toList();

  @override
  Widget build(BuildContext context) {
    final opts = _options;
    return Padding(
      padding: EdgeInsets.fromLTRB(KSpace.lg, KSpace.lg, KSpace.lg, KSpace.lg + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_isNew ? 'New decision' : 'Decision', style: Theme.of(context).textTheme.titleLarge),
            TextField(key: const Key('gj-q'), controller: _q, decoration: const InputDecoration(labelText: 'Question'),
                onChanged: (_) => setState(() {})),
            TextField(key: const Key('gj-opts'), controller: _opts, maxLines: 3,
                decoration: const InputDecoration(labelText: 'Options (one per line, max 3)'), onChanged: (_) => setState(() {})),
            const SizedBox(height: KSpace.sm),
            Wrap(
              spacing: KSpace.sm,
              children: [
                for (var i = 0; i < opts.length; i++)
                  ChoiceChip(label: Text(opts[i]), selected: _choice == i,
                      onSelected: (v) => setState(() => _choice = v ? i : null)),
              ],
            ),
            TextField(controller: _why, decoration: const InputDecoration(labelText: 'Why (optional)')),
            DropdownButton<String?>(
              isExpanded: true,
              value: _metric,
              hint: const Text('Number to check after 2 weeks (optional)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('No automatic check')),
                for (final m in widget.metrics) DropdownMenuItem<String?>(value: '${m['id']}', child: Text('${m['label']}')),
              ],
              onChanged: (v) => setState(() => _metric = v),
            ),
            TextField(controller: _out, decoration: const InputDecoration(labelText: 'What happened (later)')),
            SwitchListTile(
              key: const Key('gj-public'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Public (in the journey, if "Decisions" is ticked)'),
              value: _public,
              onChanged: (v) => setState(() => _public = v),
            ),
            Row(
              children: [
                TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                const Spacer(),
                FilledButton(
                  key: const Key('gj-save'),
                  onPressed: _q.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, <String, dynamic>{
                          if (!_isNew) 'id': widget.decision['id'],
                          'question': _q.text.trim(),
                          'options': opts,
                          'choice': _choice != null && _choice! < opts.length ? _choice : null,
                          'why': _why.text.trim(),
                          'metric': _metric,
                          'outcome': _out.text.trim(),
                          'public': _public,
                        }),
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
