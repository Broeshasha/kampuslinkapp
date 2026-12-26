import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/logging/logger.dart';
import '../../core/theme/tokens.dart';
import '../../data/content/content_v2_study.dart' show contentV2StudyModuleProvider, v2LocalModuleId;
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider, daily5ProgressProvider;
import '../../data/lessons/lesson_providers.dart' show lessonRepositoryProvider;
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/providers.dart' show modulesStreamProvider;
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'brain_strings.dart';

/// A brain screen with nothing to show yet (new student, new subject): one
/// friendly line and what to do now. Main button = today's Daily 5; once it
/// is done (or the stream is not known), the first lesson.
class StartHereView extends ConsumerWidget {
  const StartHereView({super.key, this.moduleId});

  /// The subject, or null (the lesson button then opens Study).
  final int? moduleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final daily5 = ref.watch(bacStreamProvider) != null && !ref.watch(daily5ProgressProvider).done;
    return Center(
      child: SingleChildScrollView(
        key: const ValueKey('start-here'),
        padding: const EdgeInsets.all(KSpace.xl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.flag_rounded, size: 48, color: fc.brand),
              const SizedBox(height: KSpace.md),
              Text(
                BrainStrings.of(context).startHereLine,
                textAlign: TextAlign.center,
                style: FType.body.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.xl),
              if (daily5) ...[
                FilledButton(
                  key: const ValueKey('start-here-daily5'),
                  style: FhemtColors.mainButton(fc.brand, minimumSize: const Size.fromHeight(52)),
                  onPressed: () => unawaited(context.push('/daily5')),
                  child: Text(FhemtStrings.of(context).daily5, textAlign: TextAlign.center),
                ),
                const SizedBox(height: KSpace.sm),
              ],
              FirstLessonButton(moduleId: moduleId, main: !daily5),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Start the first lesson" of [moduleId]; [anySubject] = of the student's
/// first subject; neither = Study.
class FirstLessonButton extends ConsumerStatefulWidget {
  const FirstLessonButton({super.key, this.moduleId, this.anySubject = false, this.main = false});

  final int? moduleId;
  final bool anySubject;

  /// The main (filled) button of the screen.
  final bool main;

  @override
  ConsumerState<FirstLessonButton> createState() => _FirstLessonButtonState();
}

class _FirstLessonButtonState extends ConsumerState<FirstLessonButton> {
  bool _busy = false;

  /// The first lesson not done yet, from the phone only; no lesson stored =
  /// the subject page (it downloads them); no subject = Study.
  Future<String> _target() async {
    var id = widget.moduleId;
    if (id == null && widget.anySubject) {
      await ref.read(modulesStreamProvider.future);
      if (!mounted) return '/modules';
      final mine = ref.read(visibleModulesProvider).value ?? const [];
      if (mine.isNotEmpty) id = mine.first.id;
    }
    if (id == null) return '/modules';
    // the same lessons as the subject page: Content V2 when it is ready
    final v2 = ref.exists(contentV2StudyModuleProvider(id)) && ref.read(contentV2StudyModuleProvider(id)).value != null;
    final repo = ref.read(lessonRepositoryProvider);
    for (final local in [if (v2) v2LocalModuleId(id), id]) {
      final lessons = await repo.watchLessons(local).first;
      if (lessons.isEmpty) continue;
      final next = lessons.firstWhere((l) => !l.done, orElse: () => lessons.first);
      return '/modules/$id/lesson/${next.lesson.id}';
    }
    return '/modules/$id';
  }

  Future<void> _open() async {
    if (_busy) return;
    _busy = true;
    final router = GoRouter.of(context);
    final nav = Navigator.of(context, rootNavigator: true);
    var to = '/modules';
    try {
      to = await _target().timeout(const Duration(seconds: 3));
    } catch (e, st) {
      appLog.error(e, st, reason: 'first lesson');
    }
    _busy = false;
    if (!mounted) return;
    // these screens are pushed above the tabs: close them, or the lesson
    // would open underneath
    nav.popUntil((r) => r.settings is Page || r.isFirst);
    router.go(to);
  }

  @override
  Widget build(BuildContext context) {
    final study = widget.moduleId == null && !widget.anySubject;
    final label = Text(
      study ? FhemtStrings.of(context).tabStudy : BrainStrings.of(context).firstLesson,
      textAlign: TextAlign.center,
    );
    return widget.main
        ? FilledButton(
            key: const ValueKey('start-here-lesson'),
            style: FhemtColors.mainButton(context.fc.brand, minimumSize: const Size.fromHeight(52)),
            onPressed: _open,
            child: label,
          )
        : OutlinedButton(
            key: const ValueKey('start-here-lesson'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: _open,
            child: label,
          );
  }
}
