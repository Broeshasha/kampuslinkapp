import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/tokens.dart';
import '../../data/games/games_providers.dart';
import '../../data/lessons/lesson_providers.dart' show lessonDoneProvider;
import '../../data/profile/study_level.dart' show visibleModulesProvider;
import '../../data/reels/reels_source.dart' show ReelScope;
import '../../data/resume/resume_store.dart';
import '../../ui/fhemt/play_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../games/games_pages.dart' show GamesMapPage, gameLang, startLevel;

/// Opens what [item] points at: the lesson, the cards at the card where
/// the student stopped, or the level's start sheet (the map when the level
/// cannot be found any more).
Future<void> openResume(
  BuildContext context,
  WidgetRef ref,
  ResumeItem item,
) async {
  switch (item.kind) {
    case ResumeKind.lesson:
      context.go('/modules/${item.moduleId}/lesson/${item.lessonId}');
    case ResumeKind.cards:
      final route = item.moduleId <= 0
          ? Uri(
              path: '/reels',
              queryParameters: item.index > 0 ? {'start': '${item.index}'} : null,
            ).toString()
          : ReelScope(
              moduleId: item.moduleId,
              lessons: item.lessons,
            ).route(start: item.index);
      unawaited(context.push(route));
    case ResumeKind.game:
      await resumeLevel(
        context,
        ref,
        moduleId: item.moduleId,
        chapterRef: item.chapterRef ?? '',
        level: item.level ?? 1,
      );
  }
}

/// The level's start sheet (as on the map); the subject's map when the
/// world or level is gone (content republished) or nothing loads.
Future<void> resumeLevel(
  BuildContext context,
  WidgetRef ref, {
  required int moduleId,
  required String chapterRef,
  required int level,
}) async {
  final lang = gameLang(context);
  GameModule? module;
  try {
    module = await ref.read(gameModuleProvider((moduleId, lang)).future);
  } catch (_) {
    module = null;
  }
  if (!context.mounted) return;
  final i = module == null
      ? -1
      : module.worlds.indexWhere((w) => w.chapterRef == chapterRef);
  if (module == null ||
      i < 0 ||
      level < 1 ||
      level > module.worlds[i].levels.length) {
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => GamesMapPage(moduleId: moduleId),
        ),
      ),
    );
    return;
  }
  await startLevel(context, ref, module, i, level);
}

/// «Continue …» above the nav bar on every tab root (Home v2 brief B): the
/// last unfinished game / lesson / cards session; hidden when there is
/// none; tap = resume; «×» = gone (one tap).
class ResumeBar extends ConsumerWidget {
  const ResumeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = ref.watch(resumeProvider);
    if (item == null) return const SizedBox.shrink();
    // a lesson finished elsewhere (its quiz, another phone's sync): gone
    final lessonId = item.kind == ResumeKind.lesson ? item.lessonId : null;
    if (lessonId != null &&
        ref.watch(lessonDoneProvider(lessonId)).value == true) {
      final store = ref.read(resumeProvider.notifier);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(store.finished(item)),
      );
      return const SizedBox.shrink();
    }
    final names = <int, String>{
      for (final m in ref.watch(visibleModulesProvider).value ?? const [])
        m.id: m.name,
    };
    return ResumeBarView(
      item: item,
      subjectName: names[item.moduleId] ?? '',
      onOpen: () => openResume(context, ref, item),
      onDismiss: () => ref.read(resumeProvider.notifier).dismiss(),
    );
  }
}

/// The bar itself (golden screens / tests draw it with fixed data).
class ResumeBarView extends StatelessWidget {
  const ResumeBarView({
    super.key,
    required this.item,
    required this.onOpen,
    required this.onDismiss,
    this.subjectName = '',
  });

  final ResumeItem item;
  final String subjectName;
  final VoidCallback onOpen, onDismiss;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final p = PlayStrings.of(context);
    final general = item.moduleId <= 0;
    final subject = general ? null : subjectForModule(item.moduleId);
    final accent = subject == null ? fc.brand : fc.subject(subject);
    final (icon, kind) = switch (item.kind) {
      ResumeKind.lesson => (Icons.menu_book_rounded, p.kindLesson),
      ResumeKind.game => (Icons.sports_esports_rounded, p.kindGame),
      ResumeKind.cards => (Icons.style_rounded, p.kindCards),
    };
    final title = item.title.isNotEmpty
        ? item.title
        : general
        ? p.todaysCards
        : subjectName.isNotEmpty
        ? subjectName
        : kind;
    final caption = [
      p.resume,
      kind,
      if (subjectName.isNotEmpty && title != subjectName) subjectName,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, minHeight: 56),
          child: Material(
            key: const ValueKey('resume-bar'),
            color: fc.surfaceRaised,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KRadius.button),
              side: BorderSide(color: fc.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  KSpace.md,
                  KSpace.xs,
                  0,
                  KSpace.xs,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: fc.tint(accent, 0.18),
                      ),
                      child: Icon(icon, size: 20, color: fc.readable(accent)),
                    ),
                    const SizedBox(width: KSpace.md),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FType.caption.copyWith(color: fc.textSoft),
                          ),
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FType.label.copyWith(
                              color: fc.text,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.play_arrow_rounded,
                      color: fc.readable(accent),
                    ),
                    IconButton(
                      key: const ValueKey('resume-dismiss'),
                      tooltip: p.hide,
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: onDismiss,
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: fc.textSoft,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
