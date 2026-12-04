import 'package:flutter/material.dart';

import '../../../data/games/game_bot.dart';
import '../tokens.dart';

/// The Fhemt bot: an ORIGINAL simple robot drawn in code (no copied
/// character). Higher tiers get one more antenna light and a visor stripe;
/// the legend wears a small graduation cap (bac).
class FhemtRobot extends StatelessWidget {
  const FhemtRobot({super.key, this.size = 48, this.level = 1, this.color});

  final double size;
  final int level;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Semantics(
      label: 'bot',
      excludeSemantics: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _RobotPainter(
          body: color ?? fc.bot,
          face: fc.surface,
          ink: fc.isDark ? const Color(0xFF0B0D12) : fc.text,
          tier: GameBot.tier(level),
        ),
      ),
    );
  }
}

class _RobotPainter extends CustomPainter {
  _RobotPainter({required this.body, required this.face, required this.ink, required this.tier});

  final Color body, face, ink;
  final BotTier tier;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final p = Paint()..isAntiAlias = true;
    // antenna (1 light; 2 from "sharp")
    p
      ..color = body
      ..strokeWidth = s * 0.04
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(s * 0.5, s * 0.22), Offset(s * 0.5, s * 0.1), p);
    canvas.drawCircle(Offset(s * 0.5, s * 0.08), s * 0.05, p);
    if (tier.index >= BotTier.sharp.index) {
      canvas.drawLine(Offset(s * 0.32, s * 0.24), Offset(s * 0.26, s * 0.13), p);
      canvas.drawCircle(Offset(s * 0.25, s * 0.11), s * 0.035, p);
    }
    // head
    final head = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.14, s * 0.2, s * 0.72, s * 0.56),
      Radius.circular(s * 0.16),
    );
    canvas.drawRRect(head, Paint()..color = body);
    // ears
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.06, s * 0.38, s * 0.1, s * 0.2), Radius.circular(s * 0.04)),
      Paint()..color = body,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.84, s * 0.38, s * 0.1, s * 0.2), Radius.circular(s * 0.04)),
      Paint()..color = body,
    );
    // face plate
    final plate = RRect.fromRectAndRadius(
      Rect.fromLTWH(s * 0.22, s * 0.3, s * 0.56, s * 0.36),
      Radius.circular(s * 0.11),
    );
    canvas.drawRRect(plate, Paint()..color = face);
    if (tier.index >= BotTier.expert.index) {
      canvas.drawRect(
        Rect.fromLTWH(s * 0.22, s * 0.36, s * 0.56, s * 0.03),
        Paint()..color = body.withValues(alpha: 0.35),
      );
    }
    // eyes + smile (always friendly)
    final eye = Paint()..color = ink;
    canvas.drawCircle(Offset(s * 0.38, s * 0.45), s * 0.05, eye);
    canvas.drawCircle(Offset(s * 0.62, s * 0.45), s * 0.05, eye);
    final smile = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.035
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCenter(center: Offset(s * 0.5, s * 0.53), width: s * 0.2, height: s * 0.12),
      0.3,
      2.54,
      false,
      smile,
    );
    // body
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(s * 0.3, s * 0.78, s * 0.4, s * 0.18), Radius.circular(s * 0.06)),
      Paint()..color = body.withValues(alpha: 0.85),
    );
    if (tier == BotTier.legend) {
      // graduation cap
      final cap = Paint()..color = ink;
      final path = Path()
        ..moveTo(s * 0.5, s * 0.06)
        ..lineTo(s * 0.88, s * 0.17)
        ..lineTo(s * 0.5, s * 0.28)
        ..lineTo(s * 0.12, s * 0.17)
        ..close();
      canvas.drawPath(path, cap);
    }
  }

  @override
  bool shouldRepaint(_RobotPainter old) =>
      old.body != body || old.face != face || old.ink != ink || old.tier != tier;
}

/// The student on the map: a simple round avatar (no photo, no name).
class StudentAvatar extends StatelessWidget {
  const StudentAvatar({super.key, this.size = 36, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fc.surface,
        border: Border.all(color: color, width: 3),
      ),
      child: Icon(Icons.face_rounded, size: size * 0.66, color: color),
    );
  }
}
