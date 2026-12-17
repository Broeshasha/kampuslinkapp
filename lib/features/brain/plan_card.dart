import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/plan_core.dart' show minuteChoices;
import '../../brain/planner.dart' show extraAllowed;
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_plan_data.dart' show pickLang;
import '../../data/brain/brain_plan_service.dart';
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../ui/fhemt/motion.dart' show Pressable;
import '../../ui/fhemt/tokens.dart';
import 'brain_session_page.dart';
import 'brain_strings.dart';
import 'placement_page.dart';

/// Brain V1 stage 2: today's plan on Home (in the hero place, same card
/// look; brain on only). Finish line + time choice in a small sheet, the
/// calm bac line in weeks (an estimate, can be hidden), Start. No streak
/// threat, no countdown, no "you'll lose".
class BrainPlanCardView extends StatelessWidget {
  const BrainPlanCardView({
    super.key,
    required this.state,
    required this.moduleName,
    required this.onStart,
    required this.onMinutes,
    required this.onHideBac,
    this.onMore,
    this.onPlacement,
    this.onPlacementLater,
    this.onLonger,
  });

  /// Short plan: the weekly optional "make it longer" (true) / dismiss (false).
  final ValueChanged<bool>? onLonger;

  final PlanCardState state;
  final String moduleName;
  final VoidCallback onStart;
  final ValueChanged<int> onMinutes;
  final VoidCallback onHideBac;

  /// "A bit more" after the plan (null = 2 already today).
  final VoidCallback? onMore;
  final VoidCallback? onPlacement;
  final VoidCallback? onPlacementLater;

  Future<void> _sheet(BuildContext context) async {
    final b = BrainStrings.of(context);
    final m = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(b.howLong, style: FType.title),
              const SizedBox(height: KSpace.md),
              Wrap(
                spacing: KSpace.sm,
                runSpacing: KSpace.sm,
                children: [
                  for (final c in minuteChoices)
                    ChoiceChip(
                      key: ValueKey('brain-min-$c'),
                      label: Text(b.minutes(c)),
                      selected: c == state.chosenMinutes,
                      onSelected: (_) => Navigator.of(context).pop(c),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (m != null) onMinutes(m);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final b = BrainStrings.of(context);
    final subject = subjectForModule(state.plan.moduleId);
    final accent = fc.subject(subject);
    final plan = state.plan.plan;
    final learnTitle = pickLang(state.plan.learnTitle, b.lang);
    final steps = <String>[
      for (final blk in plan.blocks)
        switch (blk.kind) {
          'review' => b.blockReview,
          'learn' => learnTitle == null ? b.blockLearnPlain : b.blockLearn(learnTitle),
          'practice' => b.blockPractice,
          _ => '',
        },
    ]..removeWhere((s) => s.isEmpty);
    final bac = plan.bac;
    return Container(
      key: const ValueKey('brain-plan-card'),
      margin: const EdgeInsets.symmetric(horizontal: KSpace.lg),
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: fc.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(subject.icon, color: fc.readable(accent), size: 18),
              const SizedBox(width: KSpace.xs),
              Expanded(
                child: Text(
                  '${b.todaysPlan} · $moduleName',
                  style: FType.label.copyWith(color: fc.readable(accent)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(state.doneToday ? b.doneForToday : b.finishLine(plan.minutes), style: FType.title.copyWith(color: fc.text)),
          if (!state.doneToday && steps.isNotEmpty) ...[
            const SizedBox(height: KSpace.xs),
            Text(steps.join(' · '), style: FType.body.copyWith(color: fc.textSoft)),
          ],
          if (bac != null) ...[
            const SizedBox(height: KSpace.xs),
            Row(
              children: [
                Expanded(
                  child: Text(
                    // bac mode: a calm line with no number (no countdown, no date)
                    bac.bacMode
                        ? b.bacMode
                        : '${b.bacWeeks(bac.weeks)}${bac.estimate || state.bacEstimate ? ' ${b.bacEstimate}' : ''}',
                    key: const ValueKey('brain-bac-line'),
                    style: FType.label.copyWith(color: fc.textSoft),
                  ),
                ),
                TextButton(
                  key: const ValueKey('brain-bac-hide'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 40), foregroundColor: fc.textSoft),
                  onPressed: onHideBac,
                  child: Text(b.hide),
                ),
              ],
            ),
          ],
          const SizedBox(height: KSpace.md),
          if (!state.doneToday)
            Pressable(
              child: FilledButton(
                key: const ValueKey('brain-plan-start'),
                style: FhemtColors.mainButton(accent, minimumSize: const Size.fromHeight(52)),
                onPressed: onStart,
                child: Text(b.start),
              ),
            )
          else if (onMore != null)
            OutlinedButton(
              key: const ValueKey('brain-plan-more'),
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: onMore,
              child: Text(b.aBitMore),
            ),
          if (!state.doneToday)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('brain-plan-time'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: fc.textSoft),
                onPressed: () => _sheet(context),
                icon: const Icon(Icons.schedule_rounded, size: 18),
                label: Text(b.changeTime, style: FType.label.copyWith(color: fc.textSoft)),
              ),
            ),
          if (!state.doneToday && state.longerOffer && onLonger != null)
            Row(
              key: const ValueKey('brain-longer'),
              children: [
                Expanded(child: Text(b.longerOffer, style: FType.small.copyWith(color: fc.textSoft))),
                TextButton(onPressed: () => onLonger!(true), child: Text(b.makeLonger)),
                IconButton(
                  key: const ValueKey('brain-longer-dismiss'),
                  tooltip: b.notNow,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => onLonger!(false),
                ),
              ],
            ),
          if (state.placementOffer && onPlacement != null) ...[
            Divider(color: fc.hairline, height: KSpace.lg),
            Text(b.placementOffer, style: FType.body.copyWith(color: fc.text)),
            Wrap(
              spacing: KSpace.sm,
              children: [
                TextButton(key: const ValueKey('brain-placement-go'), onPressed: onPlacement, child: Text(b.letsGo)),
                TextButton(
                  key: const ValueKey('brain-placement-later'),
                  style: TextButton.styleFrom(foregroundColor: fc.textSoft),
                  onPressed: onPlacementLater,
                  child: Text(b.notNow),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The Home card with its providers. Nothing at all while the brain is off
/// or before today's plan exists.
class BrainPlanCard extends ConsumerWidget {
  const BrainPlanCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final st = ref.watch(brainPlanProvider).value;
    if (st == null) return const SizedBox.shrink();
    final ctl = ref.read(brainPlanProvider.notifier);
    var name = '';
    for (final m in ref.watch(visibleModulesProvider).value ?? const []) {
      if (m.id == st.plan.moduleId) name = m.name;
    }
    Future<void> open({bool extra = false}) async {
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(builder: (_) => BrainSessionPage(moduleId: st.plan.moduleId, extra: extra)),
      );
      unawaited(ctl.refresh());
    }

    return BrainPlanCardView(
      state: st,
      moduleName: name,
      onStart: open,
      onMinutes: (m) => unawaited(ctl.setMinutes(m)),
      onHideBac: () => unawaited(ctl.hideBac()),
      onMore: extraAllowed(st.extrasToday) ? () => open(extra: true) : null,
      onPlacement: () async {
        await Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute(builder: (_) => const PlacementPage()),
        );
        unawaited(ctl.ensure(force: true));
      },
      onPlacementLater: () => unawaited(ctl.dismissPlacement()),
      onLonger: (v) => unawaited(ctl.answerLonger(longer: v)),
    );
  }
}
