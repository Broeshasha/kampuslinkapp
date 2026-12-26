import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../brain/placement.dart' show recheckAllowed;
import '../../brain/skill_levels.dart';
import '../../core/theme/tokens.dart';
import '../../data/brain/brain_config.dart' show brainEnabledProvider;
import '../../data/brain/brain_plan_data.dart';
import '../../data/brain/brain_plan_service.dart';
import '../../data/content/content_v2_study.dart' show contentV2StudyModuleProvider;
import '../../ui/fhemt/tokens.dart';
import 'brain_strings.dart';
import 'placement_page.dart';
import 'start_here.dart';

/// The 4 calm colours of the skill map (no red, ever): grey, soft blue,
/// teal, green. Same in light and dark (they sit on the surface).
const skillMapColors = <SkillLevel, Color>{
  SkillLevel.newSkill: FPalette.skillNew,
  SkillLevel.learning: FPalette.skillLearning,
  SkillLevel.gettingThere: FPalette.skillGettingThere,
  SkillLevel.solid: FPalette.skillSolid,
};

class SkillDot {
  const SkillDot(this.title, this.level, {this.ready = false});
  final String title;
  final SkillLevel level;

  /// "Ready to learn": a small arrow.
  final bool ready;
}

class SkillGroup {
  const SkillGroup(this.title, this.skills);
  final String title;
  final List<SkillDot> skills;
}

/// Pure (tested): chapters as groups, skills as dots in 4 calm colours, a
/// small arrow on "ready to learn". No numbers, no red, no comparison.
class SkillMapView extends StatelessWidget {
  const SkillMapView({super.key, required this.groups, this.onLevelCheck, this.moduleId});

  final List<SkillGroup> groups;
  final VoidCallback? onLevelCheck;

  /// The subject (its first lesson is offered while the map is empty).
  final int? moduleId;

  @override
  Widget build(BuildContext context) {
    // nothing to draw yet: things to do, never only a sentence
    if (groups.isEmpty) return StartHereView(moduleId: moduleId);
    final fc = context.fc;
    final b = BrainStrings.of(context);
    Widget legend(SkillLevel l, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 12, color: skillMapColors[l]),
        const SizedBox(width: 4),
        Text(t, style: FType.label.copyWith(color: fc.textSoft)),
      ],
    );
    return ListView(
      key: const ValueKey('skill-map'),
      padding: const EdgeInsets.all(KSpace.lg),
      children: [
        Wrap(
          spacing: KSpace.md,
          runSpacing: KSpace.xs,
          children: [
            legend(SkillLevel.newSkill, b.levelNew),
            legend(SkillLevel.learning, b.levelLearning),
            legend(SkillLevel.gettingThere, b.levelGetting),
            legend(SkillLevel.solid, b.levelSolid),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.arrow_forward_rounded, size: 14, color: fc.textSoft),
                const SizedBox(width: 4),
                Text(b.readyToLearn, style: FType.label.copyWith(color: fc.textSoft)),
              ],
            ),
          ],
        ),
        for (final g in groups) ...[
          const SizedBox(height: KSpace.lg),
          if (g.title.isNotEmpty) Text(g.title, style: FType.headline.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          for (final s in g.skills)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.circle, size: 16, color: skillMapColors[s.level]),
                  const SizedBox(width: KSpace.sm),
                  Expanded(child: Text(s.title, style: FType.body.copyWith(color: fc.text))),
                  if (s.ready) Icon(Icons.arrow_forward_rounded, size: 18, color: fc.textSoft, semanticLabel: b.readyToLearn),
                ],
              ),
            ),
        ],
        if (onLevelCheck != null) ...[
          const SizedBox(height: KSpace.xl),
          OutlinedButton(
            key: const ValueKey('skill-map-level-check'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: onLevelCheck,
            child: Text(b.levelCheck),
          ),
        ],
      ],
    );
  }
}

/// Pure: the groups of a module from its brain context.
List<SkillGroup> skillGroupsOf(BrainRun run, String lang, {Map<String, Object?> chapterTitles = const {}}) {
  final groups = <String, List<SkillDot>>{};
  final ready = run.ctx.readySkills().toSet();
  for (final s in run.data.skills) {
    final title = run.data.skillTitle(s.skill.id, lang, run.ladder) ?? s.skill.id;
    groups.putIfAbsent(s.chapter, () => []).add(
      SkillDot(title, run.ctx.levelOfSkill(s.skill.id), ready: ready.contains(s.skill.id)),
    );
  }
  return [
    for (final e in groups.entries) SkillGroup(pickLang(chapterTitles[e.key], lang) ?? '', e.value),
  ];
}

/// The subject page's header icon (brain on, V2 subject only).
class SkillMapButton extends ConsumerWidget {
  const SkillMapButton({super.key, required this.moduleId});

  final int moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(brainEnabledProvider) || brainSubjectOf(moduleId) == null) return const SizedBox.shrink();
    if (ref.watch(contentV2StudyModuleProvider(moduleId)).value == null) return const SizedBox.shrink();
    // Study opened: today's plan is built in the background when missing
    Future.microtask(() => ref.read(brainPlanProvider.notifier).ensure());
    return IconButton(
      key: const ValueKey('skill-map-button'),
      tooltip: BrainStrings.of(context).skillMap,
      icon: const Icon(Icons.bubble_chart_outlined),
      onPressed: () => Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(builder: (_) => SkillMapPage(moduleId: moduleId)),
      ),
    );
  }
}

class SkillMapPage extends ConsumerWidget {
  const SkillMapPage({super.key, required this.moduleId});

  final int moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = BrainStrings.of(context);
    final run = ref.watch(brainSkillMapProvider(moduleId));
    final v2 = ref.watch(contentV2StudyModuleProvider(moduleId)).value;
    final titles = <String, Object?>{for (final c in v2?.module.chapters ?? const []) c.ref: c.title};
    return Scaffold(
      appBar: AppBar(title: Text(b.skillMap)),
      body: switch (run) {
        AsyncData(:final value) when value != null => SkillMapView(
          groups: skillGroupsOf(value, b.lang, chapterTitles: titles),
          onLevelCheck: () {
            final now = DateTime.now();
            final ym = value.state.placementYm;
            final again = ym != null && recheckAllowed(ym, (now.year, now.month));
            Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => PlacementPage(recheck: again)));
          },
        ),
        AsyncData() || AsyncError() => StartHereView(moduleId: moduleId),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}
