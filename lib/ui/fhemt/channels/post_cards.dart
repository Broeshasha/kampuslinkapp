import 'package:kampuslink/ui/fhemt/motion.dart' show WrongShake;
import 'package:flutter/material.dart';
import '../haptics.dart';

import '../../../core/theme/tokens.dart';
import '../../../render/math_text.dart';
import '../core/core_loop.dart' show contentDirection;
import '../fhemt_strings.dart';
import '../look.dart';
import '../models.dart';
import '../skeleton.dart';
import '../tokens.dart';
import 'channel_widgets.dart';

/// One post in a channel feed: the type card + reactions + preset replies.
class ChannelPostView extends StatelessWidget {
  const ChannelPostView({
    super.key,
    required this.post,
    required this.subject,
    required this.now,
    this.showReplies = true,
    this.onReact,
    this.onReply,
    this.onAnswer,
    this.onReport,
    this.onOpenLesson,
  });

  final ChannelPost post;
  final FSubject subject;
  final DateTime now;
  final bool showReplies;

  /// Taps (null = look only, e.g. the gallery).
  final ValueChanged<String?>? onReact;
  final ValueChanged<String>? onReply;
  final ValueChanged<int>? onAnswer;
  final VoidCallback? onReport;
  final VoidCallback? onOpenLesson;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    if (post.hidden) {
      return _Shell(
        child: Row(
          children: [
            Icon(Icons.visibility_off_outlined, color: fc.textSoft, size: 18),
            const SizedBox(width: KSpace.sm),
            Text(
              s.beingChecked,
              style: FType.small.copyWith(color: fc.textSoft),
            ),
          ],
        ),
      );
    }
    final accent = chapterAccent(
      subject,
      (post.raw['chapter'] as int?) ?? 0,
      cdnAccent: post.raw['accent'] as String?,
    );
    final body = switch (post.type) {
      PostType.lesson => LessonOfDayCard(
        data: post.raw,
        accent: accent,
        onStudy: onOpenLesson,
      ),
      PostType.poll => PollPostCard(
        data: post.raw,
        accent: accent,
        onAnswer: onAnswer,
      ),
      PostType.mistake => MistakeCard(data: post.raw),
      PostType.session => SessionCard(data: post.raw, now: now, accent: accent),
      PostType.reveal => AnswerRevealCard(data: post.raw),
      PostType.simple => SimpleExplanationCard(data: post.raw, accent: accent),
      PostType.note => NoteCard(data: post.raw, accent: accent),
    };
    return _Shell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          body,
          const SizedBox(height: KSpace.md),
          ReactionBar(
            counts: post.reactions,
            mine: post.myReaction,
            onChanged: onReact,
          ),
          if (showReplies &&
              post.type != PostType.session &&
              post.type != PostType.note) ...[
            const SizedBox(height: KSpace.sm),
            PresetReplies(counts: post.replies, onSend: onReply),
          ],
          const SizedBox(height: KSpace.xs),
          Row(
            children: [
              if (onReport != null)
                TextButton.icon(
                  onPressed: onReport,
                  icon: const Icon(Icons.flag_outlined, size: 16),
                  label: Text(s.thisIsWrong),
                  style: TextButton.styleFrom(
                    foregroundColor: fc.textSoft,
                    textStyle: fFont(FType.caption),
                  ),
                ),
              const Spacer(),
              Text(
                fTime(post.at),
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: 6),
    padding: const EdgeInsets.all(KSpace.lg),
    decoration: BoxDecoration(
      color: context.fc.surface,
      borderRadius: BorderRadius.circular(KRadius.card),
    ),
    child: child,
  );
}

class _Kicker extends StatelessWidget {
  const _Kicker({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Row(
      children: [
        Icon(icon, size: 16, color: fc.readable(color)),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: FType.label.copyWith(color: fc.readable(color)),
          ),
        ),
      ],
    );
  }
}

String _t(Map<String, dynamic> d, String key, String lang) =>
    pickText(d[key], lang);

/// 08:00 - one concept, opens the lesson.
class LessonOfDayCard extends StatelessWidget {
  const LessonOfDayCard({
    super.key,
    required this.data,
    required this.accent,
    this.onStudy,
  });

  final Map<String, dynamic> data;
  final Color accent;
  final VoidCallback? onStudy;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 72,
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KRadius.chip),
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: [accent, fc.tint(accent, 0.25)],
            ),
          ),
          child: Row(
            children: [
              ChapterCover(
                accent: HSLColor.fromColor(accent).withLightness(0.3).toColor(),
                number: (data['chapter'] as int?) ?? 1,
                progress: (data['progress'] as num?)?.toDouble() ?? 0,
                size: 52,
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Text(
                  s.lessonOfDay,
                  style: FType.label.copyWith(
                    color: FhemtColors.onColor(accent),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.md),
        ContentText(
          _t(data, 'title', s.lang),
          style: FType.headline.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.xs),
        ContentText(
          _t(data, 'summary', s.lang),
          maxLines: 3,
          style: FType.body.copyWith(color: fc.textSoft),
        ),
        const SizedBox(height: KSpace.md),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: FhemtColors.mainFill(accent),
            foregroundColor: FhemtColors.onMain,
          ),
          onPressed: onStudy ?? () {},
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(s.studyIt),
        ),
      ],
    );
  }
}

/// 13:00 - question as a poll. No %, no counts before answering; class %
/// after, only from 5 real answers.
class PollPostCard extends StatefulWidget {
  const PollPostCard({
    super.key,
    required this.data,
    required this.accent,
    this.initialChoice,
    this.onAnswer,
  });

  final Map<String, dynamic> data;
  final Color accent;
  final int? initialChoice;
  final ValueChanged<int>? onAnswer;

  @override
  State<PollPostCard> createState() => _PollPostCardState();
}

class _PollPostCardState extends State<PollPostCard> {
  late int? _choice = widget.initialChoice ?? widget.data['my_choice'] as int?;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final options = [
      for (final o in (widget.data['options'] as List? ?? const []))
        pickText(o, s.lang),
    ];
    final correct = widget.data['correct'] as int?;
    final year = widget.data['year'] as int?;
    final counts = [
      for (var i = 0; i < options.length; i++)
        (widget.data['counts'] is List &&
                (widget.data['counts'] as List).length > i &&
                (widget.data['counts'] as List)[i] is int)
            ? (widget.data['counts'] as List)[i] as int
            : 0,
    ];
    // The student's own answer counts too.
    if (_choice != null && widget.data['my_choice'] == null) {
      counts[_choice!]++;
    }
    final result = PollResult(counts: counts);
    final answered = _choice != null;
    final showClass =
        answered && result.enough && widget.data['counts'] is List;
    final pct = result.percents;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _Kicker(
                icon: Icons.help_outline_rounded,
                text: s.homeQotd,
                color: widget.accent,
              ),
            ),
            if (year != null)
              Text(
                s.bacYear(year),
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
          ],
        ),
        const SizedBox(height: KSpace.sm),
        ContentText(
          _t(widget.data, 'question', s.lang),
          style: FType.bodyStrong.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.md),
        for (var i = 0; i < options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: KSpace.sm),
            child: _PollOption(
              label: options[i],
              percent: showClass ? pct[i] : null,
              state: !answered
                  ? _OptState.open
                  : i == correct
                  ? _OptState.right
                  : i == _choice
                  ? _OptState.wrong
                  : _OptState.other,
              animate: look.d(FMotion.slow),
              onTap: answered
                  ? null
                  : () {
                      Haptics.light();
                      setState(() => _choice = i);
                      widget.onAnswer?.call(i);
                    },
            ),
          ),
        Text(
          !answered
              ? s.answerToSee
              : showClass
              ? s.answersCount(result.total)
              : s.resultsAfter5,
          style: FType.caption.copyWith(color: fc.textSoft),
        ),
      ],
    );
  }
}

enum _OptState { open, right, wrong, other }

class _PollOption extends StatelessWidget {
  const _PollOption({
    required this.label,
    required this.percent,
    required this.state,
    required this.animate,
    this.onTap,
  });

  final String label;
  final int? percent;
  final _OptState state;
  final Duration animate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final colour = switch (state) {
      _OptState.right => fc.success,
      _OptState.wrong => fc.wrong,
      _ => fc.textSoft,
    };
    final r = BorderRadius.circular(KRadius.chip);
    return WrongShake(
      active: state == _OptState.wrong,
      child: Semantics(
      button: onTap != null,
      label: [
        label,
        if (state == _OptState.right) '✓',
        if (state == _OptState.wrong) '✗',
        if (percent != null) '$percent%',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: r,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            color: fc.surfaceSunken,
            borderRadius: r,
            border: Border.all(
              color: state == _OptState.open || state == _OptState.other
                  ? fc.hairline
                  : colour,
              width: state == _OptState.right || state == _OptState.wrong
                  ? 1.5
                  : 1,
            ),
          ),
          child: Stack(
            children: [
              if (percent != null)
                Positioned.fill(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: percent! / 100),
                      duration: animate,
                      builder: (context, v, _) => FractionallySizedBox(
                        widthFactor: v,
                        heightFactor: 1,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color:
                                (state == _OptState.right
                                        ? fc.success
                                        : state == _OptState.wrong
                                        ? fc.wrong
                                        : fc.textFaint)
                                    .withValues(alpha: 0.18),
                            borderRadius: r,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.md,
                  vertical: KSpace.sm,
                ),
                child: Row(
                  children: [
                    if (state == _OptState.right || state == _OptState.wrong)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: Icon(
                          state == _OptState.right
                              ? Icons.check_circle_rounded
                              : Icons.cancel_rounded,
                          size: 18,
                          color: colour,
                        ),
                      ),
                    Expanded(
                      child: ContentText(
                        label,
                        style: FType.body.copyWith(color: fc.text),
                      ),
                    ),
                    if (percent != null) ...[
                      const SizedBox(width: KSpace.md),
                      Text(
                        '$percent%',
                        style: FType.number(14, color: fc.text),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    );
  }
}

/// 18:00 - find the wrong line.
class MistakeCard extends StatefulWidget {
  const MistakeCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  State<MistakeCard> createState() => _MistakeCardState();
}

class _MistakeCardState extends State<MistakeCard> {
  int? _tapped;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final lines = [
      for (final l in (widget.data['lines'] as List? ?? const []))
        pickText(l, s.lang),
    ];
    final wrong = widget.data['wrong_line'] as int?;
    final done = _tapped != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Kicker(
          icon: Icons.search_rounded,
          text: s.mistakeOfDay,
          color: fc.warning,
        ),
        const SizedBox(height: KSpace.sm),
        ContentText(
          _t(widget.data, 'intro', s.lang),
          style: FType.bodyStrong.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.xs),
        Text(s.findMistake, style: FType.small.copyWith(color: fc.textSoft)),
        const SizedBox(height: KSpace.sm),
        for (var i = 0; i < lines.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: InkWell(
              borderRadius: BorderRadius.circular(KRadius.chip),
              onTap: done ? null : () => setState(() => _tapped = i),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.md,
                  vertical: KSpace.sm,
                ),
                decoration: BoxDecoration(
                  color: done && i == wrong
                      ? fc.tint(fc.wrong, 0.2)
                      : done && i == _tapped
                      ? fc.tint(fc.warning, 0.15)
                      : fc.surfaceSunken,
                  borderRadius: BorderRadius.circular(KRadius.chip),
                ),
                child: Row(
                  children: [
                    Text(
                      '${i + 1}',
                      style: FType.number(13, color: fc.textSoft),
                    ),
                    const SizedBox(width: KSpace.sm),
                    Expanded(
                      child: Directionality(
                        // Worked maths lines read left to right.
                        textDirection: TextDirection.ltr,
                        child: MathText(
                          lines[i],
                          style: FType.body.copyWith(color: fc.text),
                        ),
                      ),
                    ),
                    if (done && i == wrong)
                      Icon(Icons.close_rounded, color: fc.wrong, size: 18),
                  ],
                ),
              ),
            ),
          ),
        if (done) ...[
          const SizedBox(height: KSpace.xs),
          ContentText(
            _t(widget.data, 'why', s.lang),
            style: FType.small.copyWith(color: fc.text),
          ),
        ],
      ],
    );
  }
}

/// 20:00 - study session: upcoming / live / ended (from real times).
class SessionCard extends StatefulWidget {
  const SessionCard({
    super.key,
    required this.data,
    required this.now,
    required this.accent,
    this.bellOn = false,
  });

  final Map<String, dynamic> data;
  final DateTime now;
  final Color accent;
  final bool bellOn;

  @override
  State<SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<SessionCard> {
  bool _in = false;
  late bool _notify = widget.bellOn;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final start = parseTime(widget.data['starts_at']);
    final end = parseTime(widget.data['ends_at']);
    final now = widget.now;
    final live =
        start != null &&
        end != null &&
        !now.isBefore(start) &&
        now.isBefore(end);
    final ended = end != null && !now.isBefore(end);
    final studying = realCount(widget.data['studying_now']);
    final hours = realCount(widget.data['room_hours']);
    final a = widget.accent;
    return Container(
      padding: const EdgeInsets.all(KSpace.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KRadius.chip),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fc.tint(a, live ? 0.42 : 0.26), fc.tint(a, 0.08)],
        ),
        border: live ? Border.all(color: fc.live.withValues(alpha: 0.7)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (live) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: fc.live,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  live
                      ? s.sessionLive
                      : start == null
                      ? s.sessionStarts
                      : s.sessionAt(fTime(start)),
                  style: FType.label.copyWith(
                    color: live ? fc.readable(fc.live) : fc.readable(a),
                  ),
                ),
              ),
              Icon(Icons.timer_outlined, size: 16, color: fc.textSoft),
              const SizedBox(width: 4),
              Text(s.rhythm, style: FType.caption.copyWith(color: fc.textSoft)),
            ],
          ),
          const SizedBox(height: KSpace.sm),
          Text(
            _t(widget.data, 'topic', s.lang),
            style: FType.headline.copyWith(color: fc.text),
          ),
          const SizedBox(height: KSpace.md),
          if (ended)
            Text(
              hours != null ? s.roomStudied(hours) : s.sessionStarts,
              style: FType.bodyStrong.copyWith(color: fc.textSoft),
            )
          else ...[
            if (live && studying != null)
              Padding(
                padding: const EdgeInsets.only(bottom: KSpace.sm),
                child: Text(
                  s.studyingNow(studying),
                  style: FType.small.copyWith(color: fc.text),
                ),
              ),
            if (live)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: FhemtColors.mainFill(_in ? fc.success : a),
                  foregroundColor: FhemtColors.onMain,
                ),
                onPressed: () => setState(() => _in = true),
                child: Text(_in ? '✓ ${s.imIn}' : s.imIn),
              )
            else if (!_notify)
              OutlinedButton.icon(
                onPressed: () => setState(() => _notify = true),
                icon: const Icon(Icons.notifications_none_rounded),
                label: Text(s.notifyMe),
              )
            else
              Row(
                children: [
                  Icon(
                    Icons.notifications_active_rounded,
                    size: 18,
                    color: fc.readable(a),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    s.remindMe,
                    style: FType.label.copyWith(color: fc.readable(a)),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// 21:30 - the right answer + short explanation; Save.
class AnswerRevealCard extends StatefulWidget {
  const AnswerRevealCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  State<AnswerRevealCard> createState() => _AnswerRevealCardState();
}

class _AnswerRevealCardState extends State<AnswerRevealCard> {
  bool _saved = false;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Kicker(
          icon: Icons.lightbulb_outline_rounded,
          text: s.answerReveal,
          color: fc.success,
        ),
        const SizedBox(height: KSpace.sm),
        ContentText(
          _t(widget.data, 'question', s.lang),
          style: FType.small.copyWith(color: fc.textSoft),
        ),
        const SizedBox(height: KSpace.sm),
        Container(
          padding: const EdgeInsets.all(KSpace.md),
          decoration: BoxDecoration(
            color: fc.tint(fc.success, 0.14),
            borderRadius: BorderRadius.circular(KRadius.chip),
          ),
          child: Row(
            children: [
              Icon(Icons.check_circle_rounded, color: fc.success, size: 20),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: ContentText(
                  _t(widget.data, 'answer', s.lang),
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.sm),
        ContentText(
          _t(widget.data, 'explanation', s.lang),
          style: FType.body.copyWith(color: fc.text),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _saved = !_saved),
            icon: Icon(
              _saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
            ),
            label: Text(_saved ? s.saved : s.save),
          ),
        ),
      ],
    );
  }
}

/// «فهمتها؟» - simple explanation, Got it / Still lost, Full lesson.
/// A plain message from the Fhemt team (official / countdown channels):
/// "From the Fhemt team", a title, the text. No study buttons, no replies.
class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.data, required this.accent});
  final Map<String, dynamic> data;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final title = _t(data, 'title', s.lang);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: fc.tint(accent, 0.22),
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                s.fromFhemtTeam,
                style: FType.label.copyWith(color: fc.readable(accent)),
              ),
            ),
          ],
        ),
        if (title.isNotEmpty) ...[
          const SizedBox(height: KSpace.sm),
          ContentText(title, style: FType.headline.copyWith(color: fc.text)),
        ],
        const SizedBox(height: KSpace.sm),
        ContentText(
          _t(data, 'text', s.lang),
          style: FType.body.copyWith(color: fc.text),
        ),
      ],
    );
  }
}

class SimpleExplanationCard extends StatefulWidget {
  const SimpleExplanationCard({
    super.key,
    required this.data,
    required this.accent,
    this.onFullLesson,
  });

  final Map<String, dynamic> data;
  final Color accent;
  final VoidCallback? onFullLesson;

  @override
  State<SimpleExplanationCard> createState() => _SimpleExplanationCardState();
}

enum _Understood { none, gotIt, lost }

class _SimpleExplanationCardState extends State<SimpleExplanationCard> {
  _Understood _u = _Understood.none;
  bool _simpler = false;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final a = widget.accent;
    final hasVideo = widget.data['has_video'] == true;
    final simplerText = _t(widget.data, 'simpler', s.lang);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: fc.tint(a, 0.22),
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                s.simpleExplanation,
                style: FType.label.copyWith(color: fc.readable(a)),
              ),
            ),
            const Spacer(),
            PopupMenuButton<String>(
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              icon: Icon(Icons.more_horiz_rounded, color: fc.textSoft),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'wrong', child: Text(s.thisIsWrong)),
              ],
            ),
          ],
        ),
        Text(s.fhemtha, style: FType.caption.copyWith(color: fc.textSoft)),
        ContentText(
          _t(widget.data, 'concept', s.lang),
          style: FType.headline.copyWith(color: fc.text),
        ),
        const SizedBox(height: KSpace.sm),
        ContentText(
          _simpler && simplerText.isNotEmpty
              ? simplerText
              : _t(widget.data, 'text', s.lang),
          style: FType.body.copyWith(color: fc.text),
        ),
        if (_t(widget.data, 'example', s.lang).isNotEmpty) ...[
          const SizedBox(height: KSpace.sm),
          Container(
            padding: const EdgeInsets.all(KSpace.md),
            decoration: BoxDecoration(
              color: fc.surfaceSunken,
              borderRadius: BorderRadius.circular(KRadius.chip),
              border: BorderDirectional(start: BorderSide(color: a, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.example,
                  style: FType.label.copyWith(color: fc.readable(a)),
                ),
                const SizedBox(height: 2),
                ContentText(
                  _t(widget.data, 'example', s.lang),
                  style: FType.small.copyWith(color: fc.text),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: KSpace.md),
        if (_u == _Understood.none)
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: FhemtColors.mainFill(fc.success),
                    foregroundColor: FhemtColors.onMain,
                  ),
                  onPressed: () => setState(() => _u = _Understood.gotIt),
                  child: Text(s.gotIt),
                ),
              ),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _u = _Understood.lost),
                  child: Text(s.stillLost),
                ),
              ),
            ],
          )
        else if (_u == _Understood.gotIt)
          Row(
            children: [
              Icon(Icons.check_circle_rounded, color: fc.success, size: 20),
              const SizedBox(width: 6),
              Text(
                s.presetGotIt,
                style: FType.bodyStrong.copyWith(color: fc.text),
              ),
            ],
          )
        else
          Wrap(
            spacing: KSpace.sm,
            children: [
              if (simplerText.isNotEmpty && !_simpler)
                OutlinedButton(
                  onPressed: () => setState(() => _simpler = true),
                  child: Text(s.evenSimpler),
                ),
              if (hasVideo)
                OutlinedButton.icon(
                  onPressed: () {},
                  icon: const Icon(Icons.play_circle_outline_rounded),
                  label: Text(s.watchVideo),
                ),
            ],
          ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(
            onPressed: widget.onFullLesson ?? () {},
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(s.fullLesson),
                const SizedBox(width: 4),
                // Mirrors in Arabic (matchTextDirection).
                const Icon(Icons.arrow_forward_rounded, size: 18),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Post content (bac text, often Arabic): keeps its own reading direction in
/// a fr / en app, maths drawn; UI labels around it keep the app's direction.
class ContentText extends StatelessWidget {
  const ContentText(this.text, {super.key, this.style, this.maxLines});

  final String text;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final dir = contentDirection(text);
    return Directionality(
      textDirection: dir,
      child: SizedBox(
        width: double.infinity,
        child: MathText(
          text,
          style: style,
          maxLines: maxLines,
          shrinkMath: true,
          textAlign: TextAlign.start,
        ),
      ),
    );
  }
}
