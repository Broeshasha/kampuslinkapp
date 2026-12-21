import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import '../celebration_burst.dart';
import 'haptics.dart';
import 'look.dart';
import 'sounds.dart';

/// Prefs key: the day today's-plan confetti was last shown ("2026-12-08").
const planConfettiKey = 'p2_plan_confetti_day';

/// true once per calendar day for [key] (then false until tomorrow), and
/// remembers it. Celebrations stay special: never twice the same day, even
/// after a restart. Never throws (no prefs = no celebration).
bool takeOncePerDay(SharedPreferences prefs, String key, DateTime now) {
  try {
    final day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
    if (prefs.getString(key) == day) return false;
    prefs.setString(key, day);
    return true;
  } catch (_) {
    return false;
  }
}

/// polish 11: the end of a good game (Night Battle, a challenge result, the
/// Daily 5 done, the placement result). Once: the win sound (silent when
/// sounds are off), a success vibration (haptics setting) and a confetti
/// burst that stays light on lite phones. Put it in a Stack over the page.
class WinMoment extends StatefulWidget {
  const WinMoment({super.key, this.feedback = true});

  /// false = confetti only (the page already played its sound + vibration).
  final bool feedback;

  @override
  State<WinMoment> createState() => _WinMomentState();
}

class _WinMomentState extends State<WinMoment> {
  @override
  void initState() {
    super.initState();
    if (!widget.feedback) return;
    GameSounds.win();
    Haptics.success();
  }

  @override
  Widget build(BuildContext context) => const Positioned.fill(
    child: IgnorePointer(child: CelebrationBurst(style: 'confetti', liteSafe: true)),
  );
}

/// A number that counts up to [value] (XP, streak days) once, 0.9 s, ease
/// out. Reduce motion: the number at once. Western digits, fixed width.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, this.from = 0, this.style, this.prefix = '', this.suffix = ''});

  final int value;
  final int from;
  final TextStyle? style;
  final String prefix, suffix;

  @override
  Widget build(BuildContext context) {
    final style = (this.style ?? DefaultTextStyle.of(context).style).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (!FhemtLook.of(context).animate || value == from) {
      return Text('$prefix$value$suffix', style: style, textDirection: TextDirection.ltr);
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: from.toDouble(), end: value.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) =>
          Text('$prefix${v.round()}$suffix', style: style, textDirection: TextDirection.ltr),
    );
  }
}
