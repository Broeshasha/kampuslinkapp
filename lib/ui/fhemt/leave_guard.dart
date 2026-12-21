import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../features/daily5/fhemt_frame.dart' show FhemtFrame;
import 'games_strings.dart';

/// What the "leave?" question says (polish pack item 2). Only for screens
/// where one back swipe loses something live: the Night Battle game, Daily 5,
/// the lesson quiz. Normal pages never ask.
enum LeaveKind { nightBattle, daily5, quiz }

/// Texts: ar / fr / en, NEEDS NATIVE CHECK (ar + fr).
String leaveQuestion(BuildContext context, LeaveKind kind) {
  final lang = GamesStrings.of(context).lang;
  String t(String ar, String fr, String en) => switch (lang) {
    'ar' => ar,
    'fr' => fr,
    _ => en,
  };
  return switch (kind) {
    LeaveKind.nightBattle => t(
      'تخرج من معركة الليل؟ ستفوتك الأسئلة القادمة.',
      'Quitter la Bataille de nuit ? Tu vas rater les prochaines questions.',
      'Leave the Night Battle? You will miss the next questions.',
    ),
    LeaveKind.daily5 => t(
      'تخرج من تحدي اليوم؟ إجاباتك محفوظة، يمكنك الإكمال لاحقًا اليوم.',
      'Quitter le défi du jour ? Tes réponses sont gardées, tu peux finir plus tard aujourd\'hui.',
      'Leave today\'s challenge? Your answers are saved; you can finish later today.',
    ),
    LeaveKind.quiz => t(
      'تخرج من الاختبار؟ إجاباتك حتى الآن محفوظة.',
      'Quitter le quiz ? Tes réponses jusqu\'ici sont gardées.',
      'Leave the quiz? Your answers so far are kept.',
    ),
  };
}

/// Asks "leave?" ; true = leave.
Future<bool> askLeave(BuildContext context, LeaveKind kind) async {
  final g = GamesStrings.of(context);
  final leave = await showDialog<bool>(
    context: context,
    builder: (d) => FhemtFrame(
      child: AlertDialog(
        content: Text(leaveQuestion(context, kind)),
        actions: [
          TextButton(
            key: const ValueKey('leave-stay'),
            onPressed: () => Navigator.of(d).pop(false),
            child: Text(g.stay),
          ),
          TextButton(
            key: const ValueKey('leave-go'),
            onPressed: () => Navigator.of(d).pop(true),
            child: Text(g.leave),
          ),
        ],
      ),
    ),
  );
  return leave == true;
}

/// Wraps a live screen: the Android back button / gesture asks first while
/// [active]; [onLeave] runs after "Leave".
class LeaveGuard extends StatelessWidget {
  const LeaveGuard({
    super.key,
    required this.active,
    required this.kind,
    this.onLeave,
    required this.child,
  });

  final bool active;
  final LeaveKind kind;

  /// null = close this page (back to the page below, else Home).
  final VoidCallback? onLeave;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !active,
    onPopInvokedWithResult: (did, _) async {
      if (did) return;
      if (!await askLeave(context, kind) || !context.mounted) return;
      if (onLeave != null) return onLeave!();
      final nav = Navigator.of(context);
      if (nav.canPop()) {
        nav.pop(); // pop() itself never asks again
      } else {
        GoRouter.of(context).go('/home');
      }
    },
    child: child,
  );
}
