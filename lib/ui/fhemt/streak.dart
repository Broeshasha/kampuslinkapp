import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import 'fhemt_strings.dart';
import 'look.dart';
import 'motion.dart';
import 'tokens.dart';

/// Milestones (PLAN_COMEBACK): 3, 7, 14, 30, 50, 66, 100, 200, 365.
const streakMilestones = [3, 7, 14, 30, 50, 66, 100, 200, 365];

/// The flame colour for the highest milestone reached (DESIGN_SPEC 6.6).
Color flameColor(FhemtColors fc, int bestMilestone) {
  if (bestMilestone >= 365) return const Color(0xFFFFC94A);
  if (bestMilestone >= 200) return const Color(0xFFFFE3A3);
  if (bestMilestone >= 100) return fc.xp;
  if (bestMilestone >= 66) return const Color(0xFF2EC4B6);
  if (bestMilestone >= 50) return const Color(0xFF4F8CFF);
  if (bestMilestone >= 30) return const Color(0xFFA66BFF);
  if (bestMilestone >= 14) return const Color(0xFFE8559C);
  if (bestMilestone >= 7) return const Color(0xFFFF5A36);
  if (bestMilestone >= 3) return const Color(0xFFFFA62B);
  return fc.flame;
}

int bestMilestoneFor(int streak) =>
    streakMilestones.lastWhere((m) => m <= streak, orElse: () => 0);

int? nextMilestoneFor(int streak) {
  for (final m in streakMilestones) {
    if (m > streak) return m;
  }
  return null;
}

/// 🔥 + number for the Home top bar. Outlined with a progress ring while
/// today is not done; grey pause badge on paused days.
class StreakFlame extends StatelessWidget {
  const StreakFlame({
    super.key,
    required this.streak,
    this.todayDone = false,
    this.todayProgress = 0,
    this.paused = false,
    this.onTap,
  });

  final int streak;
  final bool todayDone;

  /// 0..1 of today's goal (5 answers or 1 episode).
  final double todayProgress;
  final bool paused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final colour = paused
        ? fc.textFaint
        : streak == 0
        ? fc.textFaint
        : flameColor(fc, bestMilestoneFor(streak));
    final filled = todayDone && !paused && streak > 0;
    final look = FhemtLook.of(context);
    return Semantics(
      button: onTap != null,
      label: paused
          ? s.paused
          : '${s.daysInRow(streak)}${todayDone ? '' : ', ${(todayProgress * 100).round()}%'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(FRadius.pill),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsetsDirectional.fromSTEB(6, 4, KSpace.md, 4),
          decoration: BoxDecoration(
            color: filled ? fc.tint(colour, 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(FRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 30,
                height: 30,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (!filled && !paused && streak > 0)
                      CustomPaint(
                        size: const Size(30, 30),
                        painter: _ProgressRing(
                          todayProgress.clamp(0, 1),
                          colour,
                          fc.hairline,
                        ),
                      ),
                    // the flame lights up with a spring pop when today is
                    // done (still with reduce motion)
                    AnimatedSwitcher(
                      duration: look.d(FSpring.popTime),
                      switchInCurve: FSpring.pop,
                      transitionBuilder: (child, a) => ScaleTransition(
                        scale: Tween<double>(begin: 0.4, end: 1).animate(a),
                        child: FadeTransition(opacity: a, child: child),
                      ),
                      child: Icon(
                        paused
                            ? Icons.pause_circle_outline_rounded
                            : filled
                            ? Icons.local_fire_department_rounded
                            : Icons.local_fire_department_outlined,
                        key: ValueKey(paused ? 'p' : filled ? 'f' : 'o'),
                        size: 20,
                        color: colour,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 2),
              // a new day counted: the number rolls up
              AnimatedSwitcher(
                duration: look.d(FMotion.normal),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.4),
                      end: Offset.zero,
                    ).animate(a),
                    child: child,
                  ),
                ),
                child: Text(
                  fNum(streak),
                  key: ValueKey(streak),
                  style: FType.number(
                    16,
                    color: paused ? fc.textSoft : fc.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgressRing extends CustomPainter {
  _ProgressRing(this.fraction, this.color, this.track);
  final double fraction;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (fraction > 0) {
      canvas.drawArc(
        r,
        -math.pi / 2,
        math.pi * 2 * fraction,
        false,
        p..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ProgressRing o) =>
      o.fraction != fraction || o.color != color || o.track != track;
}

/// 🧊 x/3.
class FreezeCounter extends StatelessWidget {
  const FreezeCounter({super.key, required this.count, this.max = 3});

  final int count, max;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Semantics(
      label: '${s.freezes} ${s.freezesCount(count, max)}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < max; i++)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 2),
              child: Icon(
                Icons.ac_unit_rounded,
                size: 18,
                color: i < count ? fc.ice : fc.hairline,
              ),
            ),
          const SizedBox(width: KSpace.xs),
          Text(
            s.freezesCount(count, max),
            style: FType.number(14, color: fc.textSoft),
          ),
        ],
      ),
    );
  }
}

enum StreakDay { done, freeze, repair, pause, missed, empty, today }

/// One week of the streak calendar.
class StreakWeekStrip extends StatelessWidget {
  const StreakWeekStrip({
    super.key,
    required this.days,
    required this.labels,
    this.color,
  });

  final List<StreakDay> days;
  final List<String> labels;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final c = color ?? fc.flame;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < days.length; i++)
          Column(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: switch (days[i]) {
                    StreakDay.done => fc.tint(c, 0.85),
                    StreakDay.freeze => fc.tint(fc.ice, 0.35),
                    StreakDay.repair => fc.tint(c, 0.35),
                    StreakDay.pause => fc.surfaceSunken,
                    _ => fc.surfaceSunken,
                  },
                  borderRadius: BorderRadius.circular(10),
                  border: days[i] == StreakDay.today
                      ? Border.all(color: c, width: 2)
                      : null,
                ),
                child: Icon(
                  switch (days[i]) {
                    StreakDay.done => Icons.local_fire_department_rounded,
                    StreakDay.freeze => Icons.ac_unit_rounded,
                    StreakDay.repair => Icons.build_rounded,
                    StreakDay.pause => Icons.pause_rounded,
                    _ => null,
                  },
                  size: 18,
                  color: days[i] == StreakDay.done
                      ? FhemtColors.onColor(fc.tint(c, 0.85))
                      : days[i] == StreakDay.freeze
                      ? fc.ice
                      : fc.textSoft,
                ),
              ),
              const SizedBox(height: KSpace.xs),
              Text(
                labels[i],
                style: FType.caption.copyWith(color: fc.textSoft),
              ),
            ],
          ),
      ],
    );
  }
}

/// The streak sheet body (look only; data from get_streak later).
class StreakSheetPreview extends StatelessWidget {
  const StreakSheetPreview({
    super.key,
    required this.streak,
    required this.answersToday,
    required this.freezes,
    required this.week,
    required this.weekLabels,
  });

  final int streak, answersToday, freezes;
  final List<StreakDay> week;
  final List<String> weekLabels;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final colour = flameColor(fc, bestMilestoneFor(streak));
    final next = nextMilestoneFor(streak);
    final done = answersToday >= 5;
    return Container(
      padding: const EdgeInsets.all(KSpace.xl),
      decoration: BoxDecoration(
        color: fc.surfaceRaised,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(KRadius.sheet),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: fc.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: KSpace.lg),
          Row(
            children: [
              Icon(
                Icons.local_fire_department_rounded,
                color: colour,
                size: 40,
              ),
              const SizedBox(width: KSpace.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.streakSheetTitle,
                      style: FType.small.copyWith(color: fc.textSoft),
                    ),
                    Text(
                      s.daysInRow(streak),
                      style: FType.title.copyWith(color: fc.text),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KSpace.lg),
          Text(
            done ? s.todayDone : s.todayProgress(answersToday, 5),
            style: FType.bodyStrong.copyWith(color: fc.text),
          ),
          const SizedBox(height: KSpace.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(FRadius.pill),
            child: LinearProgressIndicator(
              value: (answersToday / 5).clamp(0, 1),
              minHeight: 8,
              backgroundColor: fc.surfaceSunken,
              color: colour,
            ),
          ),
          const SizedBox(height: KSpace.xl),
          StreakWeekStrip(days: week, labels: weekLabels, color: colour),
          const SizedBox(height: KSpace.xl),
          Row(
            children: [
              Expanded(
                child: Text(
                  s.freezes,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
              FreezeCounter(count: freezes),
            ],
          ),
          const SizedBox(height: KSpace.xs),
          Text(s.howToEarn, style: FType.small.copyWith(color: fc.textSoft)),
          if (next != null) ...[
            const SizedBox(height: KSpace.lg),
            Text(
              s.nextMilestone(next),
              style: FType.small.copyWith(color: fc.textSoft),
            ),
          ],
        ],
      ),
    );
  }
}

/// Full-screen milestone moment (once per milestone). Tap anywhere after
/// 0.6 s to skip; a still card when reduce motion is on.
class MilestoneCelebration extends StatefulWidget {
  const MilestoneCelebration({
    super.key,
    required this.milestone,
    required this.onContinue,
    this.onShare,
  });

  final int milestone;
  final VoidCallback onContinue;
  final VoidCallback? onShare;

  @override
  State<MilestoneCelebration> createState() => _MilestoneCelebrationState();
}

class _MilestoneCelebrationState extends State<MilestoneCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: FMotion.celebrate,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (FhemtLook.of(context).animate) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final look = FhemtLook.of(context);
    final colour = flameColor(fc, widget.milestone);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if ((_c.lastElapsedDuration ?? Duration.zero) >
                const Duration(milliseconds: 600) ||
            _c.isCompleted) {
          widget.onContinue();
        }
      },
      child: ColoredBox(
        color: fc.bg.withValues(alpha: 0.985),
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = FMotion.curveIn.transform(_c.value);
            final shown = (widget.milestone * t).round();
            return Stack(
              children: [
                if (look.animate)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _BurstPainter(
                        progress: _c.value,
                        color: colour,
                        count: look.lite ? 30 : 60,
                      ),
                    ),
                  ),
                // small phones, landscape, large text: scrolls
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(KSpace.xl),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 0.6 + 0.4 * t,
                          child: Icon(
                            Icons.local_fire_department_rounded,
                            size: 120,
                            color: colour,
                          ),
                        ),
                        Text(
                          fNum(shown),
                          style: FType.number(64, color: fc.text),
                        ),
                        const SizedBox(height: KSpace.sm),
                        Text(
                          s.celebrateTitle(widget.milestone),
                          textAlign: TextAlign.center,
                          style: FType.display.copyWith(color: fc.text),
                        ),
                        const SizedBox(height: KSpace.sm),
                        Text(
                          s.celebrateLine,
                          textAlign: TextAlign.center,
                          style: FType.body.copyWith(color: fc.textSoft),
                        ),
                        const SizedBox(height: KSpace.xl),
                        if (widget.onShare != null)
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: widget.onShare,
                              icon: const Icon(Icons.ios_share_rounded),
                              label: Text(s.share),
                            ),
                          ),
                        const SizedBox(height: KSpace.sm),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: FhemtColors.mainFill(colour),
                              foregroundColor: FhemtColors.onMain,
                            ),
                            onPressed: widget.onContinue,
                            child: Text(s.continueLabel),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.progress,
    required this.color,
    required this.count,
  });

  final double progress;
  final Color color;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final centre = Offset(size.width / 2, size.height * 0.38);
    final r = math.Random(66);
    final p = Paint();
    final maxR = size.shortestSide * 0.6;
    for (var i = 0; i < count; i++) {
      final angle = r.nextDouble() * math.pi * 2;
      final speed = 0.4 + r.nextDouble() * 0.6;
      final d = maxR * speed * Curves.easeOut.transform(progress);
      final o = centre + Offset(math.cos(angle) * d, math.sin(angle) * d);
      p.color = (i.isEven ? color : const Color(0xFFFFE3A3)).withValues(
        alpha: (1 - progress).clamp(0, 1),
      );
      canvas.drawCircle(o, 2.5 + r.nextDouble() * 3, p);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter o) => o.progress != progress;
}

/// Share card: flame, number, level, app name. NO username (minors).
class StreakShareCard extends StatelessWidget {
  const StreakShareCard({super.key, required this.streak, this.level});

  final int streak;
  final int? level;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final colour = flameColor(fc, bestMilestoneFor(streak));
    return AspectRatio(
      aspectRatio: 4 / 5,
      child: Container(
        padding: const EdgeInsets.all(KSpace.xl),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(KRadius.card),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [fc.tint(colour, 0.45), fc.surface],
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.local_fire_department_rounded, size: 72, color: colour),
            Text(fNum(streak), style: FType.number(56, color: fc.text)),
            Text(
              s.daysInRowLabel(streak),
              style: FType.headline.copyWith(color: fc.text),
            ),
            if (level != null)
              Padding(
                padding: const EdgeInsets.only(top: KSpace.xs),
                child: Text(
                  'Lv $level',
                  style: FType.label.copyWith(color: fc.textSoft),
                ),
              ),
            const Spacer(),
            Text(
              'Fhemt · فهمت',
              style: FType.label.copyWith(color: fc.textSoft),
            ),
          ],
        ),
      ),
    );
  }
}
