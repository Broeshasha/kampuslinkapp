import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../../../core/theme/tokens.dart';
import '../channels/channel_screens.dart' show FLoad;
import '../fhemt_strings.dart';
import '../look.dart';
import '../skeleton.dart';
import '../tokens.dart';
import 'study_models.dart';

// ------------------------------------------------------------ subjects

/// Study tab home: continue card, bac papers in plain sight, subject cards.
class StudySubjectsView extends StatelessWidget {
  const StudySubjectsView({
    super.key,
    required this.subjects,
    this.load = FLoad.ready,
    this.continueTitle,
    this.onOpen,
  });

  final List<StudySubject> subjects;
  final FLoad load;
  final String? continueTitle;
  final ValueChanged<StudySubject>? onOpen;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final children = <Widget>[
      Padding(
        padding: EdgeInsets.fromLTRB(
          KSpace.lg,
          top + KSpace.md,
          KSpace.lg,
          KSpace.sm,
        ),
        child: Text(s.mySubjects, style: FType.title.copyWith(color: fc.text)),
      ),
      if (load == FLoad.offline)
        Center(
          child: StateNote(kind: StateNoteKind.offline, text: s.offlineStudy),
        ),
      if (load == FLoad.error)
        Center(
          child: StateNote(
            kind: StateNoteKind.error,
            text: s.couldntRefresh,
            onRetry: () {},
          ),
        ),
    ];
    if (load == FLoad.loading) {
      children.add(
        const SkeletonShimmer(
          child: Padding(
            padding: EdgeInsets.all(KSpace.lg),
            child: Column(
              children: [
                SkeletonBlock(height: 72, radius: KRadius.card),
                SizedBox(height: KSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: SkeletonBlock(height: 150, radius: KRadius.card),
                    ),
                    SizedBox(width: KSpace.md),
                    Expanded(
                      child: SkeletonBlock(height: 150, radius: KRadius.card),
                    ),
                  ],
                ),
                SizedBox(height: KSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: SkeletonBlock(height: 150, radius: KRadius.card),
                    ),
                    SizedBox(width: KSpace.md),
                    Expanded(
                      child: SkeletonBlock(height: 150, radius: KRadius.card),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } else if (subjects.isEmpty) {
      children.add(StateNote(kind: StateNoteKind.empty, text: s.emptySubjects));
    } else {
      if (continueTitle != null) {
        children.add(
          _ContinueCard(title: continueTitle!, subject: subjects.first.subject),
        );
      }
      children.add(const _BacPapersCard());
      children.add(
        Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth - KSpace.md) / 2;
              return Wrap(
                spacing: KSpace.md,
                runSpacing: KSpace.md,
                children: [
                  for (final sub in subjects)
                    SizedBox(
                      width: w,
                      child: SubjectCard(
                        subject: sub,
                        onTap: () => onOpen?.call(sub),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );
    }
    children.add(const SizedBox(height: 110));
    return ColoredBox(
      color: fc.bg,
      child: ListView(padding: EdgeInsets.zero, children: children),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.title, required this.subject});
  final String title;
  final FSubject subject;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(subject);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.tint(a, 0.2),
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: a, shape: BoxShape.circle),
            child: Icon(
              Icons.play_arrow_rounded,
              color: FhemtColors.onColor(a),
            ),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.continueChapter,
                  style: FType.caption.copyWith(color: fc.textSoft),
                ),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Mock exams in plain sight (they are almost unused today).
class _BacPapersCard extends StatelessWidget {
  const _BacPapersCard();

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.md, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          Icon(Icons.assignment_outlined, color: fc.brandText, size: 30),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.homeMocks,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
                Text(
                  s.bacPapers,
                  style: FType.caption.copyWith(color: fc.textSoft),
                ),
              ],
            ),
          ),
          FilledButton(onPressed: () {}, child: Text(s.start)),
        ],
      ),
    );
  }
}

/// One subject: colour, icon, progress ring, mastered units.
class SubjectCard extends StatelessWidget {
  const SubjectCard({super.key, required this.subject, this.onTap});

  final StudySubject subject;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(subject.subject);
    final pct = (subject.progress * 100).round();
    return Material(
      color: fc.tint(a, 0.16),
      borderRadius: BorderRadius.circular(KRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(KSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: a,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      subject.subject.icon,
                      color: FhemtColors.onColor(a),
                    ),
                  ),
                  const Spacer(),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CircularProgressIndicator(
                          value: subject.progress,
                          strokeWidth: 3.5,
                          backgroundColor: fc.surfaceSunken,
                          color: fc.readable(a),
                        ),
                        Text('$pct%', style: FType.number(11, color: fc.text)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: KSpace.md),
              Text(
                subject.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: FType.bodyStrong.copyWith(color: fc.text),
              ),
              const SizedBox(height: 2),
              Text(
                s.lessonsDone(subject.lessonsDone, subject.lessonsTotal),
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
              Row(
                children: [
                  Icon(Icons.workspace_premium_rounded, size: 14, color: fc.xp),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      s.unitsMastered(subject.mastered, subject.units.length),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ one subject

/// One subject: the adaptive colour wash, practice + bac papers in plain
/// sight, units with covers, rings, gold when mastered, download state.
class StudySubjectView extends StatelessWidget {
  const StudySubjectView({
    super.key,
    required this.subject,
    this.load = FLoad.ready,
    this.onOpenUnit,
    this.onBack,
  });

  final StudySubject subject;
  final FLoad load;
  final ValueChanged<StudyUnit>? onOpenUnit;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.subject(subject.subject);
    final top = MediaQuery.paddingOf(context).top;
    return AccentWash(
      accent: a,
      child: ListView(
        padding: EdgeInsets.only(top: top, bottom: 110),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: onBack,
                icon: const BackButtonIcon(),
              ),
              Expanded(
                child: Text(
                  subject.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FType.title.copyWith(color: fc.text),
                ),
              ),
              const SizedBox(width: KSpace.lg),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: Text(
              '${s.lessonsDone(subject.lessonsDone, subject.lessonsTotal)} · ${s.unitsMastered(subject.mastered, subject.units.length)}',
              style: FType.small.copyWith(color: fc.textSoft),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Row(
              children: [
                Expanded(
                  child: _BigAction(
                    icon: Icons.edit_note_rounded,
                    label: s.practice,
                    accent: a,
                  ),
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: _BigAction(
                    icon: Icons.assignment_outlined,
                    label: s.bacPapers,
                    accent: a,
                  ),
                ),
              ],
            ),
          ),
          if (load == FLoad.offline)
            Center(
              child: StateNote(
                kind: StateNoteKind.offline,
                text: s.offlineStudy,
              ),
            ),
          if (load == FLoad.error)
            Center(
              child: StateNote(
                kind: StateNoteKind.error,
                text: s.couldntRefresh,
                onRetry: () {},
              ),
            ),
          if (load == FLoad.loading)
            const SkeletonShimmer(
              child: Padding(
                padding: EdgeInsets.all(KSpace.lg),
                child: Column(
                  children: [
                    SkeletonBlock(height: 84, radius: KRadius.card),
                    SizedBox(height: KSpace.sm),
                    SkeletonBlock(height: 84, radius: KRadius.card),
                    SizedBox(height: KSpace.sm),
                    SkeletonBlock(height: 84, radius: KRadius.card),
                  ],
                ),
              ),
            )
          else
            for (final u in subject.units)
              UnitRow(
                unit: u,
                subject: subject.subject,
                offline: load == FLoad.offline,
                onTap: () => onOpenUnit?.call(u),
              ),
        ],
      ),
    );
  }
}

class _BigAction extends StatelessWidget {
  const _BigAction({
    required this.icon,
    required this.label,
    required this.accent,
  });
  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Material(
      color: fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
      child: InkWell(
        borderRadius: BorderRadius.circular(KRadius.card),
        onTap: () {},
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: KSpace.md,
            horizontal: KSpace.md,
          ),
          child: Row(
            children: [
              Icon(icon, color: fc.readable(accent)),
              const SizedBox(width: KSpace.sm),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A unit row: cover with ring (gold when mastered), title, lessons,
/// download state.
class UnitRow extends StatelessWidget {
  const UnitRow({
    super.key,
    required this.unit,
    required this.subject,
    this.offline = false,
    this.onTap,
  });

  final StudyUnit unit;
  final FSubject subject;
  final bool offline;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.chapter(subject, unit.index - 1, cdnAccent: unit.cdnAccent);
    final unavailable = offline && unit.download != UnitDownload.done;
    return Opacity(
      opacity: unavailable ? 0.55 : 1,
      child: Container(
        margin: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.sm),
        decoration: BoxDecoration(
          color: fc.surface,
          borderRadius: BorderRadius.circular(KRadius.card),
          border: unit.mastered
              ? Border.all(color: fc.xp.withValues(alpha: 0.6))
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.card),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(KSpace.md),
            child: Row(
              children: [
                ChapterCover(
                  accent: a,
                  number: unit.index,
                  progress: unit.progress,
                  mastered: unit.mastered,
                  size: 56,
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.unitN(unit.index),
                        style: FType.caption.copyWith(color: fc.readable(a)),
                      ),
                      Text(
                        unit.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: FType.bodyStrong.copyWith(color: fc.text),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: KSpace.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            s.lessonsDone(unit.lessonsDone, unit.lessonsTotal),
                            style: FType.caption.copyWith(color: fc.textSoft),
                          ),
                          if (unit.mastered)
                            Text(
                              '✦ ${s.mastered}',
                              style: FType.caption.copyWith(
                                color: fc.xp,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: KSpace.sm),
                DownloadBadge(unit: unit, offline: offline),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Download state of a unit: size + button, progress ring, done, failed.
class DownloadBadge extends StatelessWidget {
  const DownloadBadge({super.key, required this.unit, this.offline = false});

  final StudyUnit unit;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    switch (unit.download) {
      case UnitDownload.done:
        return Tooltip(
          message: s.downloaded,
          child: Icon(Icons.offline_pin_rounded, color: fc.success, size: 22),
        );
      case UnitDownload.downloading:
        return SizedBox(
          width: 36,
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: unit.downloadPct / 100,
                strokeWidth: 3,
                backgroundColor: fc.surfaceSunken,
                color: fc.brand,
              ),
              Text(
                '${unit.downloadPct}',
                style: FType.number(10, color: fc.text),
              ),
            ],
          ),
        );
      case UnitDownload.failed:
        return IconButton(
          tooltip: s.downloadFailed,
          onPressed: offline ? null : () {},
          icon: Icon(Icons.sync_problem_rounded, color: fc.warning),
        );
      case UnitDownload.none:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: s.downloadUnit(sizeLabel(unit.sizeKb)),
              onPressed: offline ? null : () {},
              icon: Icon(Icons.download_rounded, color: fc.brandText),
            ),
            Text(
              sizeLabel(unit.sizeKb),
              style: FType.caption.copyWith(color: fc.textSoft),
            ),
          ],
        );
    }
  }
}

// ------------------------------------------------------------ one unit

/// One unit: cover, download bar with size (mobile-data note), lessons,
/// practice and bac papers for this unit.
class StudyUnitView extends StatelessWidget {
  const StudyUnitView({
    super.key,
    required this.subject,
    required this.unit,
    required this.lessons,
    this.onMobileData = false,
    this.onBack,
    this.onOpenLesson,
  });

  final FSubject subject;
  final StudyUnit unit;
  final List<StudyLesson> lessons;
  final bool onMobileData;
  final VoidCallback? onBack;
  final ValueChanged<StudyLesson>? onOpenLesson;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = fc.chapter(subject, unit.index - 1, cdnAccent: unit.cdnAccent);
    final top = MediaQuery.paddingOf(context).top;
    return AccentWash(
      accent: a,
      child: ListView(
        padding: EdgeInsets.only(top: top, bottom: 110),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: onBack,
              icon: const BackButtonIcon(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
            child: Row(
              children: [
                ChapterCover(
                  accent: a,
                  number: unit.index,
                  progress: unit.progress,
                  mastered: unit.mastered,
                  size: 84,
                ),
                const SizedBox(width: KSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.unitN(unit.index),
                        style: FType.label.copyWith(color: fc.readable(a)),
                      ),
                      Text(
                        unit.title,
                        style: FType.title.copyWith(color: fc.text),
                      ),
                      Text(
                        s.lessonsDone(unit.lessonsDone, unit.lessonsTotal),
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (unit.download != UnitDownload.done)
            Container(
              margin: const EdgeInsets.fromLTRB(
                KSpace.lg,
                KSpace.lg,
                KSpace.lg,
                0,
              ),
              padding: const EdgeInsets.all(KSpace.md),
              decoration: BoxDecoration(
                color: fc.surface,
                borderRadius: BorderRadius.circular(KRadius.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (unit.download == UnitDownload.downloading) ...[
                    Text(
                      s.downloading(unit.downloadPct),
                      style: FType.label.copyWith(color: fc.text),
                    ),
                    const SizedBox(height: KSpace.sm),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(FRadius.pill),
                      child: LinearProgressIndicator(
                        value: unit.downloadPct / 100,
                        minHeight: 8,
                        backgroundColor: fc.surfaceSunken,
                        color: a,
                      ),
                    ),
                  ] else ...[
                    if (onMobileData)
                      Padding(
                        padding: const EdgeInsets.only(bottom: KSpace.sm),
                        child: Row(
                          children: [
                            Icon(
                              Icons.signal_cellular_alt_rounded,
                              size: 16,
                              color: fc.warning,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                s.onMobileData,
                                style: FType.caption.copyWith(
                                  color: fc.textSoft,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (unit.download == UnitDownload.failed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: KSpace.sm),
                        child: Text(
                          s.downloadFailed,
                          style: FType.caption.copyWith(color: fc.warning),
                        ),
                      ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: FhemtColors.mainFill(a),
                        foregroundColor: FhemtColors.onMain,
                      ),
                      onPressed: () {},
                      icon: const Icon(Icons.download_rounded),
                      label: Text(s.downloadUnit(sizeLabel(unit.sizeKb))),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.worksOffline,
                      textAlign: TextAlign.center,
                      style: FType.caption.copyWith(color: fc.textSoft),
                    ),
                  ],
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Row(
              children: [
                Expanded(
                  child: _BigAction(
                    icon: Icons.edit_note_rounded,
                    label: s.practice,
                    accent: a,
                  ),
                ),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: _BigAction(
                    icon: Icons.assignment_outlined,
                    label: s.bacPapers,
                    accent: a,
                  ),
                ),
              ],
            ),
          ),
          for (final l in lessons)
            _LessonTile(
              lesson: l,
              accent: a,
              onTap: () => onOpenLesson?.call(l),
            ),
        ],
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.lesson, required this.accent, this.onTap});
  final StudyLesson lesson;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KSpace.lg,
          vertical: KSpace.sm,
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: lesson.done ? accent : fc.surfaceRaised,
                border: lesson.started && !lesson.done
                    ? Border.all(color: accent, width: 2)
                    : null,
              ),
              alignment: Alignment.center,
              child: lesson.done
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: FhemtColors.onColor(accent),
                    )
                  : Text(
                      '${lesson.index}',
                      style: FType.number(13, color: fc.text),
                    ),
            ),
            const SizedBox(width: KSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lesson.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FType.body.copyWith(color: fc.text),
                  ),
                  Text(
                    '${s.lessonN(lesson.index)} · ${s.minutes(lesson.minutes)}',
                    style: FType.caption.copyWith(color: fc.textSoft),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: fc.textFaint),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ lesson

/// Header strip of the restyled lesson reader (chapter colour).
class LessonHeader extends StatelessWidget {
  const LessonHeader({
    super.key,
    required this.accent,
    required this.unitLabel,
    required this.title,
    required this.progress,
    this.onBack,
  });

  final Color accent;
  final String unitLabel, title;
  final double progress;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: onBack,
              icon: const BackButtonIcon(),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    unitLabel,
                    style: FType.caption.copyWith(color: fc.readable(accent)),
                  ),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FType.bodyStrong.copyWith(color: fc.text),
                  ),
                ],
              ),
            ),
            const SizedBox(width: KSpace.lg),
          ],
        ),
        LinearProgressIndicator(
          value: progress,
          minHeight: 3,
          backgroundColor: fc.surfaceSunken,
          color: accent,
        ),
      ],
    );
  }
}

/// A check question between lesson blocks: one tap, instant feedback,
/// never blocks reading (skip).
class CheckQuestionCard extends StatefulWidget {
  const CheckQuestionCard({
    super.key,
    required this.question,
    required this.accent,
    this.onAnswer,
  });

  final CheckQuestion question;
  final Color accent;
  final ValueChanged<bool>? onAnswer;

  @override
  State<CheckQuestionCard> createState() => _CheckQuestionCardState();
}

class _CheckQuestionCardState extends State<CheckQuestionCard> {
  int? _picked;
  bool _skipped = false;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final q = widget.question;
    if (_skipped) return const SizedBox.shrink();
    final answered = _picked != null;
    final right = _picked == q.correct;
    return AnimatedContainer(
      duration: look.d(FMotion.normal),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: !answered
            ? fc.tint(widget.accent, 0.12)
            : right
            ? fc.tint(fc.success, 0.16)
            : fc.tint(fc.warning, 0.14),
        borderRadius: BorderRadius.circular(KRadius.card),
        border: BorderDirectional(
          start: BorderSide(color: widget.accent, width: 4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.bolt_rounded,
                size: 18,
                color: fc.readable(widget.accent),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  s.quickQuestion,
                  style: FType.label.copyWith(
                    color: fc.readable(widget.accent),
                  ),
                ),
              ),
              if (!answered)
                TextButton(
                  onPressed: () => setState(() => _skipped = true),
                  child: Text(s.skip),
                ),
            ],
          ),
          Text(q.question, style: FType.bodyStrong.copyWith(color: fc.text)),
          const SizedBox(height: KSpace.sm),
          for (var i = 0; i < q.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: InkWell(
                borderRadius: BorderRadius.circular(KRadius.chip),
                onTap: answered
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        setState(() => _picked = i);
                        widget.onAnswer?.call(i == q.correct);
                      },
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: KSpace.md,
                    vertical: KSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: fc.surface,
                    borderRadius: BorderRadius.circular(KRadius.chip),
                    border: Border.all(
                      color: answered && i == q.correct
                          ? fc.success
                          : answered && i == _picked
                          ? fc.danger
                          : fc.hairline,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          q.options[i],
                          style: FType.body.copyWith(color: fc.text),
                        ),
                      ),
                      if (answered && i == q.correct)
                        Icon(
                          Icons.check_circle_rounded,
                          size: 18,
                          color: fc.success,
                        ),
                      if (answered && i == _picked && !right)
                        Icon(Icons.cancel_rounded, size: 18, color: fc.danger),
                    ],
                  ),
                ),
              ),
            ),
          if (answered)
            Text(
              right
                  ? '✓ ${s.correct}'
                  : '${s.rightAnswerIs} ${q.options[q.correct]}',
              style: FType.small.copyWith(color: fc.text),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ mock exams

/// Start a mock exam: paper, duration, subject 1 / 2, the two modes.
class ExamStartView extends StatefulWidget {
  const ExamStartView({
    super.key,
    required this.title,
    required this.durationLabel,
    required this.accent,
    this.onStart,
    this.onBack,
  });

  final String title, durationLabel;
  final Color accent;
  final void Function(int subjectNo, bool oneByOne)? onStart;
  final VoidCallback? onBack;

  @override
  State<ExamStartView> createState() => _ExamStartViewState();
}

class _ExamStartViewState extends State<ExamStartView> {
  int _subject = 1;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = widget.accent;
    final top = MediaQuery.paddingOf(context).top;
    Widget mode(
      IconData icon,
      String title,
      String hint,
      bool oneByOne,
      bool primary,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Material(
        color: primary ? fc.tint(a, 0.22) : fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(KRadius.card),
          onTap: () => widget.onStart?.call(_subject, oneByOne),
          child: Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Row(
              children: [
                Icon(icon, size: 30, color: fc.readable(a)),
                const SizedBox(width: KSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: FType.headline.copyWith(color: fc.text),
                      ),
                      Text(
                        hint,
                        style: FType.small.copyWith(color: fc.textSoft),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded),
              ],
            ),
          ),
        ),
      ),
    );
    return AccentWash(
      accent: a,
      child: ListView(
        padding: EdgeInsets.fromLTRB(KSpace.lg, top, KSpace.lg, 110),
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onPressed: widget.onBack,
              icon: const BackButtonIcon(),
            ),
          ),
          Text(s.homeMocks, style: FType.label.copyWith(color: fc.readable(a))),
          Text(widget.title, style: FType.title.copyWith(color: fc.text)),
          Text(
            s.duration(widget.durationLabel),
            style: FType.small.copyWith(color: fc.textSoft),
          ),
          const SizedBox(height: KSpace.lg),
          SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 1, label: Text(s.subjectN(1))),
              ButtonSegment(value: 2, label: Text(s.subjectN(2))),
            ],
            selected: {_subject},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _subject = v.first),
          ),
          const SizedBox(height: KSpace.lg),
          mode(
            Icons.filter_1_rounded,
            s.modeOneByOne,
            s.modeOneByOneHint,
            true,
            true,
          ),
          mode(
            Icons.description_outlined,
            s.modeFullPaper,
            s.modeFullPaperHint,
            false,
            false,
          ),
        ],
      ),
    );
  }
}

/// One exam question (question-by-question mode): timer, progress,
/// options, or «أجب على الورقة» with a self-check list.
class ExamQuestionView extends StatefulWidget {
  const ExamQuestionView({
    super.key,
    required this.accent,
    required this.exercise,
    required this.points,
    required this.index,
    required this.total,
    required this.timeLeft,
    required this.question,
    this.options = const [],
    this.selfCheck = const [],
  });

  final Color accent;
  final int exercise, index, total;
  final num points;
  final String timeLeft, question;

  /// Multiple choice (empty = answer on paper).
  final List<String> options;

  /// Self-check list for paper answers.
  final List<String> selfCheck;

  @override
  State<ExamQuestionView> createState() => _ExamQuestionViewState();
}

class _ExamQuestionViewState extends State<ExamQuestionView> {
  int? _picked;
  final Set<int> _checked = {};

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = widget.accent;
    final top = MediaQuery.paddingOf(context).top;
    final paper = widget.options.isEmpty;
    return ColoredBox(
      color: fc.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.fromLTRB(
              KSpace.lg,
              top + KSpace.sm,
              KSpace.lg,
              KSpace.sm,
            ),
            color: fc.tint(a, 0.14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${s.exerciseN(widget.exercise)} · ${s.points(widget.points)}',
                        style: FType.label.copyWith(color: fc.readable(a)),
                      ),
                    ),
                    Icon(Icons.timer_outlined, size: 18, color: fc.text),
                    const SizedBox(width: 4),
                    Semantics(
                      label: s.timeLeft,
                      child: Text(
                        widget.timeLeft,
                        style: FType.number(16, color: fc.text),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: KSpace.sm),
                Row(
                  children: [
                    for (var i = 0; i < widget.total; i++)
                      Expanded(
                        child: Container(
                          height: 4,
                          margin: const EdgeInsetsDirectional.only(end: 3),
                          decoration: BoxDecoration(
                            color: i < widget.index ? a : fc.surfaceSunken,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(KSpace.lg),
              children: [
                Text(
                  '${widget.index}/${widget.total}',
                  style: FType.caption.copyWith(color: fc.textSoft),
                ),
                const SizedBox(height: KSpace.xs),
                Text(
                  widget.question,
                  style: FType.body.copyWith(color: fc.text),
                ),
                const SizedBox(height: KSpace.lg),
                if (!paper)
                  for (var i = 0; i < widget.options.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: KSpace.sm),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(KRadius.chip),
                        onTap: () => setState(() => _picked = i),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          padding: const EdgeInsets.symmetric(
                            horizontal: KSpace.md,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                          decoration: BoxDecoration(
                            color: _picked == i ? fc.tint(a, 0.2) : fc.surface,
                            borderRadius: BorderRadius.circular(KRadius.chip),
                            border: Border.all(
                              color: _picked == i ? a : fc.hairline,
                            ),
                          ),
                          child: Text(
                            widget.options[i],
                            style: FType.body.copyWith(color: fc.text),
                          ),
                        ),
                      ),
                    )
                else ...[
                  Material(
                    color: fc.surface,
                    borderRadius: BorderRadius.circular(KRadius.card),
                    child: Padding(
                      padding: const EdgeInsets.all(KSpace.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.draw_outlined, color: fc.readable(a)),
                              const SizedBox(width: KSpace.sm),
                              Text(
                                s.answerOnPaper,
                                style: FType.headline.copyWith(color: fc.text),
                              ),
                            ],
                          ),
                          const SizedBox(height: KSpace.sm),
                          Text(
                            s.selfCheck,
                            style: FType.label.copyWith(color: fc.textSoft),
                          ),
                          for (var i = 0; i < widget.selfCheck.length; i++)
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: _checked.contains(i),
                              onChanged: (v) => setState(
                                () => v == true
                                    ? _checked.add(i)
                                    : _checked.remove(i),
                              ),
                              title: Text(
                                widget.selfCheck[i],
                                style: FType.small.copyWith(color: fc.text),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              KSpace.lg,
              KSpace.sm,
              KSpace.lg,
              KSpace.lg + MediaQuery.paddingOf(context).bottom,
            ),
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: FhemtColors.mainFill(a),
                foregroundColor: FhemtColors.onMain,
              ),
              onPressed: () {},
              child: Text(widget.index == widget.total ? s.finish : s.next),
            ),
          ),
        ],
      ),
    );
  }
}

/// End of a mock exam (before the correction).
class ExamSummaryView extends StatelessWidget {
  const ExamSummaryView({
    super.key,
    required this.accent,
    required this.answered,
    required this.total,
    required this.paperChecked,
    required this.paperTotal,
    required this.timeUsed,
  });

  final Color accent;
  final int answered, total, paperChecked, paperTotal;
  final String timeUsed;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    Widget line(IconData i, String t) => Padding(
      padding: const EdgeInsets.only(bottom: KSpace.md),
      child: Row(
        children: [
          Icon(i, color: fc.readable(accent)),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Text(t, style: FType.body.copyWith(color: fc.text)),
          ),
        ],
      ),
    );
    return AccentWash(
      accent: accent,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Icon(
                Icons.flag_circle_rounded,
                size: 72,
                color: fc.readable(accent),
              ),
              const SizedBox(height: KSpace.md),
              Text(
                s.summary,
                textAlign: TextAlign.center,
                style: FType.title.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.xl),
              line(
                Icons.check_circle_outline_rounded,
                s.answered(answered, total),
              ),
              line(
                Icons.draw_outlined,
                s.paperChecked(paperChecked, paperTotal),
              ),
              line(Icons.timer_outlined, s.timeUsed(timeUsed)),
              const Spacer(),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(accent),
                  foregroundColor: FhemtColors.onMain,
                ),
                onPressed: () {},
                child: Text(s.seeCorrection),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
