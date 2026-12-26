import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/streak.dart' show bestMilestoneFor, flameColor;
import '../../ui/fhemt/tokens.dart';
import '../profile/profile_page.dart' show avatarFor;

/// The colour of a common flame (the streak's own tiers: 7 / 14 / 30 / 50 /
/// 66 days). Out = grey, never red.
Color buddyFlameColor(FhemtColors fc, int flame) =>
    flame <= 0 ? fc.textFaint : flameColor(fc, bestMilestoneFor(flame));

/// Two avatars with the common flame between them. The avatars come from the
/// username (the same drawing everybody gets): never a photo.
class BuddyPairFlame extends StatelessWidget {
  const BuddyPairFlame({
    super.key,
    required this.myAvatar,
    required this.nickname,
    required this.flame,
    this.size = 76,
    this.ring,
  });

  final int myAvatar, flame;
  final String nickname;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final side = size * 0.74;
    final lap = size * 0.13;
    return ExcludeSemantics(
      child: SizedBox(
        width: size + 2 * (side - lap),
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            PositionedDirectional(start: 0, child: FhemtAvatar(id: myAvatar, size: side)),
            PositionedDirectional(end: 0, child: FhemtAvatar(id: avatarFor(nickname), size: side)),
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: ring ?? fc.surface,
              ),
              child: Icon(
                Icons.local_fire_department_rounded,
                size: size * 0.6,
                color: buddyFlameColor(fc, flame),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The soft warm card behind a flame (tone only, both themes).
class WarmCard extends StatelessWidget {
  const WarmCard({super.key, required this.child, this.onTap, this.padding});

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  static Color colorOf(FhemtColors fc) => fc.tint(fc.flame, 0.14);

  @override
  Widget build(BuildContext context) => Material(
    color: colorOf(context.fc),
    borderRadius: BorderRadius.circular(KRadius.card),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding ?? const EdgeInsets.all(KSpace.lg), child: child),
    ),
  );
}

/// The one big button of the social screens (52 dp, brand, white text).
class BigButton extends StatelessWidget {
  const BigButton({super.key, required this.label, required this.onTap, this.busy = false});

  final String label;
  final VoidCallback? onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FhemtColors.mainButton(context.fc.brand, minimumSize: const Size.fromHeight(52)),
    onPressed: busy ? null : onTap,
    child: busy
        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
        : Text(label, textAlign: TextAlign.center),
  );
}
