import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/profile/tech_option.dart';
import '../../data/prompts/prompts.dart' show PromptSession;
import '../../l10n/app_localizations.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart';

String techOptionName(AppLocalizations l10n, String code) => switch (code) {
  'civil' => l10n.techCivil,
  'electrical' => l10n.techElectrical,
  'mechanical' => l10n.techMechanical,
  'process' => l10n.techProcess,
  _ => code,
};

IconData _icon(String code) => switch (code) {
  'civil' => Icons.apartment_rounded,
  'electrical' => Icons.bolt_rounded,
  'mechanical' => Icons.settings_rounded,
  _ => Icons.science_outlined,
};

/// «Choose your technology option»: 4 choices, one tap; can be closed.
Future<void> showTechOptionSheet(BuildContext context) => showFSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => const TechOptionSheet(),
);

class TechOptionSheet extends ConsumerStatefulWidget {
  const TechOptionSheet({super.key});

  @override
  ConsumerState<TechOptionSheet> createState() => _TechOptionSheetState();
}

class _TechOptionSheetState extends ConsumerState<TechOptionSheet> {
  String? _saving;
  bool _failed = false;

  Future<void> _choose(String code) async {
    if (_saving != null) return;
    setState(() {
      _saving = code;
      _failed = false;
    });
    final ok = await ref.read(techOptionProvider.notifier).choose(code);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _saving = null;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    final t = ref.watch(techOptionProvider);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.techOptionTitle, style: FType.title.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.xs),
          Text(l10n.techOptionBody, style: FType.body.copyWith(color: fc.textSoft)),
          const SizedBox(height: KSpace.md),
          for (final code in t.options)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: Material(
                color: fc.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(KRadius.button),
                  side: BorderSide(color: t.option == code ? fc.brandText : fc.hairline),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: ValueKey('tech-$code'),
                  leading: Icon(_icon(code), color: fc.brandText),
                  title: Text(techOptionName(l10n, code), style: FType.bodyStrong.copyWith(color: fc.text)),
                  trailing: _saving == code
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : t.option == code
                      ? Icon(Icons.check_circle_rounded, color: fc.success)
                      : null,
                  onTap: () => unawaited(_choose(code)),
                ),
              ),
            ),
          if (_failed)
            Text(
              l10n.techOptionFailed,
              key: const ValueKey('tech-failed'),
              style: FType.small.copyWith(color: fc.textSoft),
            ),
        ],
      ),
    );
  }
}

/// Study tab, TM only: the small row until the option is chosen. Opening the
/// tab reads the option and shows the sheet once (never twice a day).
class TechOptionStudyRow extends ConsumerStatefulWidget {
  const TechOptionStudyRow({super.key});

  @override
  ConsumerState<TechOptionStudyRow> createState() => _TechOptionStudyRowState();
}

class _TechOptionStudyRowState extends ConsumerState<TechOptionStudyRow> {
  bool _open = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // the tab is on screen (its tickers run only then)
    final open = TickerMode.valuesOf(context).enabled;
    if (open && !_open) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_visit()));
    _open = open;
  }

  Future<void> _visit() async {
    if (!mounted || !ref.read(isTmStudentProvider)) return;
    final c = ref.read(techOptionProvider.notifier);
    await c.refresh();
    if (!mounted || !_open || !(ModalRoute.of(context)?.isCurrent ?? true) || !c.mayAsk) return;
    await c.asked();
    PromptSession.noteShown(); // no Play rating the same day
    if (mounted) await showTechOptionSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    // the stream can arrive after the tab was opened
    ref.listen(isTmStudentProvider, (_, tm) {
      if (tm && _open) unawaited(_visit());
    });
    if (!ref.watch(techOptionProvider).needed) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final fc = context.fc;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Material(
        color: fc.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.button),
          side: BorderSide(color: fc.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const ValueKey('tech-option-row'),
          dense: true,
          leading: Icon(Icons.tune_rounded, color: fc.brandText),
          title: Text(l10n.techOptionTitle, style: FType.body.copyWith(color: fc.text)),
          trailing: Icon(Icons.chevron_right_rounded, color: fc.textFaint),
          onTap: () => unawaited(showTechOptionSheet(context)),
        ),
      ),
    );
  }
}
