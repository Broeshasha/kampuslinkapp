import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/god/god_api.dart';
import '../../data/god/god_values.dart';

/// "Are you sure?" for one switch: pick the new value, read what will happen
/// and the way back; dangerous switches need YES typed. Pops with a short
/// "changed" line, or null. The server checks the whitelist and YES again.
class GodSwitchSheet extends ConsumerStatefulWidget {
  const GodSwitchSheet({super.key, required this.def});

  /// One row of god_switches(): {key, values, danger, back, value}.
  final Map<String, dynamic> def;

  @override
  ConsumerState<GodSwitchSheet> createState() => _GodSwitchSheetState();
}

class _GodSwitchSheetState extends ConsumerState<GodSwitchSheet> {
  Object? _to;
  final _yes = TextEditingController();
  bool _busy = false;
  String? _error;

  String get _key => '${widget.def['key']}';
  bool get _danger => dangerSwitches.contains(_key) || widget.def['danger'] == true;
  List<Object?> get _values => widget.def['values'] is List ? List<Object?>.from(widget.def['values'] as List) : const [];

  @override
  void dispose() {
    _yes.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    final api = ref.read(godApiProvider);
    if (api == null) return setState(() => _error = 'No network.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await api.setSwitch(_key, _to, confirm: _danger ? _yes.text.trim() : null);
      if (!mounted) return;
      if (r['ok'] == true) {
        Navigator.of(context).pop('Changed $_key: ${switchValueText(r['old'])} → ${switchValueText(r['new'])}');
        return;
      }
      setState(() => _error = switch (r['error']) {
        'type_yes' => 'Type YES (capital letters) to confirm.',
        'bad_value' => 'This value is not allowed here.',
        'unknown_key' => 'This switch cannot be changed here.',
        final e => 'Not changed: $e',
      });
    } on GodNotAdmin {
      setState(() => _error = 'Not allowed for this account.');
    } catch (_) {
      setState(() => _error = 'No network. Nothing changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final txt = switchTexts[_key];
    final t = Theme.of(context).textTheme;
    final from = widget.def['value'];
    final ok = canConfirmSwitch(danger: _danger, typed: _yes.text, from: from, to: _to);
    return Padding(
      padding: EdgeInsets.only(
        left: KSpace.lg,
        right: KSpace.lg,
        top: KSpace.lg,
        bottom: KSpace.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Are you sure?', style: t.titleLarge, key: const Key('god-sheet-title')),
            const SizedBox(height: KSpace.xs),
            Text('${txt?.title ?? _key} · now: ${switchValueText(from)}', style: t.bodyMedium),
            const SizedBox(height: KSpace.md),
            Wrap(
              spacing: KSpace.sm,
              runSpacing: KSpace.sm,
              children: [
                for (final v in _values)
                  ChoiceChip(
                    key: Key('god-value-$v'),
                    label: Text(switchValueText(v)),
                    selected: '$_to' == '$v' && _to != null,
                    onSelected: '$v' == '$from' ? null : (_) => setState(() => _to = v),
                  ),
              ],
            ),
            if (_to != null && txt != null) ...[
              const SizedBox(height: KSpace.md),
              Text('What will happen', style: t.labelLarge),
              Text(txt.happens(_to), key: const Key('god-sheet-happens')),
              const SizedBox(height: KSpace.sm),
              Text('The way back', style: t.labelLarge),
              Text(txt.back, key: const Key('god-sheet-back')),
            ],
            if (_danger) ...[
              const SizedBox(height: KSpace.md),
              Text('This switch reaches students. Type YES to confirm.', style: TextStyle(color: context.kc.warning)),
              TextField(
                key: const Key('god-yes'),
                controller: _yes,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(hintText: 'YES'),
                onChanged: (_) => setState(() {}),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: KSpace.sm),
              Text(_error!, key: const Key('god-sheet-error'), style: TextStyle(color: context.kc.danger)),
            ],
            const SizedBox(height: KSpace.md),
            Row(
              children: [
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                const Spacer(),
                FilledButton(
                  key: const Key('god-sheet-change'),
                  onPressed: ok && !_busy ? _change : null,
                  child: Text(_busy ? 'Changing…' : 'Change'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
