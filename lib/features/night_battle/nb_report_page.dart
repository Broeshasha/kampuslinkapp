import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../render/math_text.dart';
import '../../ui/fhemt/core/core_loop.dart' show contentDirection;
import '../../ui/fhemt/nb_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'nb_models.dart';
import 'nb_repository.dart';
import 'nb_widgets.dart';

final _reportProvider = FutureProvider.autoDispose.family<NbReport, String>(
  (ref, gameId) => ref.watch(nbRepositoryProvider).report(gameId),
);

/// "My report": the questions I missed, each with the right answer and the
/// solution (`GET /live/<id>/report`).
class NbReportPage extends ConsumerWidget {
  const NbReportPage({super.key, required this.gameId});
  final String gameId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = NbStrings.of(context);
    final async = ref.watch(_reportProvider(gameId));
    return FhemtFrame(
      child: Scaffold(
        appBar: AppBar(title: Text(s.myReport)),
        body: SafeArea(
          top: false,
          child: async.when(
            data: (r) => NbReportView(report: r),
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _Retry(
              text: e is NbException && e.code == 'offline'
                  ? s.offline
                  : e is NbException && e.code == 'auth'
                  ? s.error('auth')
                  : s.reportNotReady,
              onRetry: () => ref.invalidate(_reportProvider(gameId)),
            ),
          ),
        ),
      ),
    );
  }
}

class NbReportView extends StatelessWidget {
  const NbReportView({super.key, required this.report});
  final NbReport report;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    final r = report;
    return ListView(
      padding: const EdgeInsets.all(KSpace.lg),
      children: [
        NbColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!r.played)
                Text(s.notPlayed, style: FType.body.copyWith(color: fc.textSoft))
              else ...[
                Wrap(
                  spacing: KSpace.sm,
                  runSpacing: KSpace.xs,
                  children: [
                    if (r.rank != null && r.n != null)
                      NbPill(text: s.finished(r.rank!, r.n!), color: fc.night, icon: Icons.emoji_events_outlined),
                    if (r.score != null) NbPill(text: '${r.score} ${s.points}', color: fc.xp),
                    if (r.golden) NbPill(text: s.goldenOk, color: fc.xp),
                  ],
                ),
                const SizedBox(height: KSpace.lg),
                Text(s.missed, style: FType.headline.copyWith(color: fc.text)),
                const SizedBox(height: KSpace.sm),
                if (r.missed.isEmpty)
                  Text(s.noMissed, style: FType.body.copyWith(color: fc.textSoft))
                else
                  for (final q in r.missed) ...[
                    NbSolvedCard(q: q),
                    const SizedBox(height: KSpace.md),
                  ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A question with its right answer and solution (report and replay).
class NbSolvedCard extends StatelessWidget {
  const NbSolvedCard({super.key, required this.q, this.showQuestion = true});
  final NbSolved q;
  final bool showQuestion;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = NbStrings.of(context);
    final right = q.correct >= 0 && q.correct < q.opts.length ? q.opts[q.correct] : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showQuestion) ...[
          NbQuestionCard(text: q.text, round: q.round, bac: q.bac, fig: q.fig),
          const SizedBox(height: KSpace.xs),
        ],
        Container(
          padding: const EdgeInsets.all(KSpace.md),
          decoration: BoxDecoration(
            color: fc.tint(fc.success, 0.12),
            borderRadius: BorderRadius.circular(KRadius.card),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.rightAnswer, style: FType.label.copyWith(color: fc.textSoft)),
              Directionality(
                textDirection: contentDirection(right),
                child: MathText(right, shrinkMath: true, style: FType.bodyStrong.copyWith(color: fc.text)),
              ),
              if (q.sol.trim().isNotEmpty) ...[
                const SizedBox(height: KSpace.sm),
                Text(s.solution, style: FType.label.copyWith(color: fc.textSoft)),
                Directionality(
                  textDirection: contentDirection(q.sol),
                  child: MathText(q.sol, shrinkMath: true, style: FType.body.copyWith(color: fc.text)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center, style: FType.body.copyWith(color: fc.text)),
            const SizedBox(height: KSpace.md),
            OutlinedButton(onPressed: onRetry, child: Text(NbStrings.of(context).retry)),
          ],
        ),
      ),
    );
  }
}
