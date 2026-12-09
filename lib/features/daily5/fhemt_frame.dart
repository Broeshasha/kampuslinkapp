import 'package:flutter/material.dart';

import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/theme.dart';
import '../../ui/responsive.dart';

/// Phase 2 screens inside today's app: the new theme + look around [child].
/// [phone]: a full-screen game / cards / Reels page: on tablets and laptops
/// it sits in a phone-shaped centre ([PhoneFrame], lib/ui/responsive.dart);
/// on phones nothing changes. [phoneWidth]: that centre's width.
class FhemtFrame extends StatelessWidget {
  const FhemtFrame({
    super.key,
    required this.child,
    this.phone = false,
    this.phoneWidth = KResponsive.phone,
  });

  final Widget child;
  final bool phone;
  final double phoneWidth;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final theme = dark ? FhemtTheme.dark() : FhemtTheme.light();
    // sheets / dialogs get their text style from the route above: set it
    return Theme(
      data: theme,
      child: DefaultTextStyle.merge(
        style: theme.textTheme.bodyMedium,
        child: FhemtLook(
          child: phone ? PhoneFrame(width: phoneWidth, child: child) : child,
        ),
      ),
    );
  }
}
