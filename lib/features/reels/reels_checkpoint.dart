import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/reels/reel.dart';
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart';

/// Nav V2 (founder 16 Dec): no hard stop at 30 cards any more. Every 30
/// cards a gentle pause: «30 done! Quick 3-question quiz?» with the quiz or
/// «Keep going». No streak pressure, no guilt text; it can always be
/// closed. The feed still ends honestly (reelsMaxItems, the end card).
const reelsCheckpointEvery = 30;

/// Questions in the quick quiz.
const reelsCheckpointQuestions = 3;

/// true when the pager settled on reel [index] of [length] and a pause
/// belongs there: after each 30 cards, never on the end card.
bool isReelsCheckpoint(int index, int length) =>
    index > 0 && index < length && index % reelsCheckpointEvery == 0;

/// The quick quiz: up to 3 items of the cards just seen, questions first
/// (in the order seen), then flash cards. Videos never.
List<Reel> checkpointQuiz(List<Reel> seen) {
  final questions = [for (final r in seen) ?(r is QuestionReel ? r : null)];
  final cards = [for (final r in seen) ?(r is FlashReel ? r : null)];
  return <Reel>[...questions, ...cards].take(reelsCheckpointQuestions).toList();
}

/// Builds one quiz item (the Reels cards themselves); [onNext] = the next
/// quiz item.
typedef CheckpointCardBuilder = Widget Function(
  BuildContext context,
  Reel reel,
  VoidCallback onNext,
);

/// The pause sheet. Returns when it is closed (either button, a tap
/// outside, Back).
Future<void> showReelsCheckpoint(
  BuildContext context, {
  required int done,
  required List<Reel> quiz,
  required CheckpointCardBuilder card,
}) => showFSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => ReelsCheckpointSheet(done: done, quiz: quiz, card: card),
);

class ReelsCheckpointSheet extends StatefulWidget {
  const ReelsCheckpointSheet({
    super.key,
    required this.done,
    required this.quiz,
    required this.card,
  });

  final int done;
  final List<Reel> quiz;
  final CheckpointCardBuilder card;

  @override
  State<ReelsCheckpointSheet> createState() => _ReelsCheckpointSheetState();
}

class _ReelsCheckpointSheetState extends State<ReelsCheckpointSheet> {
  bool _quiz = false;
  int _at = 0;

  void _close() => Navigator.of(context).maybePop();

  void _next() {
    if (_at < widget.quiz.length - 1) setState(() => _at++);
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final sh = ShellStrings.of(context);
    if (!_quiz) {
      return SafeArea(
        child: Padding(
          key: const ValueKey('reels-checkpoint'),
          padding: const EdgeInsets.fromLTRB(
            KSpace.xl,
            KSpace.xl,
            KSpace.xl,
            KSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: fc.tint(fc.brand, 0.22),
                  ),
                  child: Icon(
                    Icons.emoji_events_outlined,
                    size: 32,
                    color: fc.readable(fc.brand),
                  ),
                ),
              ),
              const SizedBox(height: KSpace.lg),
              Text(
                sh.checkpointTitle(widget.done),
                textAlign: TextAlign.center,
                style: FType.headline.copyWith(color: fc.text),
              ),
              const SizedBox(height: KSpace.xl),
              if (widget.quiz.isNotEmpty) ...[
                FilledButton.icon(
                  key: const ValueKey('checkpoint-quiz'),
                  onPressed: () => setState(() => _quiz = true),
                  icon: const Icon(Icons.quiz_rounded),
                  label: Text(sh.checkpointQuiz),
                ),
                const SizedBox(height: KSpace.sm),
              ],
              TextButton(
                key: const ValueKey('checkpoint-keep-going'),
                onPressed: _close,
                child: Text(sh.checkpointKeepGoing),
              ),
            ],
          ),
        ),
      );
    }
    final last = _at >= widget.quiz.length - 1;
    final r = widget.quiz[_at];
    return SafeArea(
      child: SizedBox(
        key: const ValueKey('reels-checkpoint-quiz'),
        height: MediaQuery.sizeOf(context).height * 0.82,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KSpace.lg,
            KSpace.md,
            KSpace.lg,
            KSpace.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      sh.checkpointQuiz,
                      style: FType.title.copyWith(color: fc.text),
                    ),
                  ),
                  Text(
                    '${_at + 1}/${widget.quiz.length}',
                    style: FType.number(13, color: fc.textSoft),
                  ),
                ],
              ),
              const SizedBox(height: KSpace.sm),
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey('checkpoint-item-${r.id}'),
                  child: widget.card(context, r, _next),
                ),
              ),
              const SizedBox(height: KSpace.sm),
              if (last)
                FilledButton(
                  key: const ValueKey('checkpoint-back'),
                  onPressed: _close,
                  child: Text(sh.checkpointBack),
                )
              else
                TextButton(
                  key: const ValueKey('checkpoint-next'),
                  onPressed: _next,
                  child: Text(sh.reelNext),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
