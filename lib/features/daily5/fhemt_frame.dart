import 'package:flutter/material.dart';

import '../../ui/fhemt/look.dart';
import '../../ui/fhemt/theme.dart';

/// Phase 2 screens inside today's app: the new theme + look around [child].
class FhemtFrame extends StatelessWidget {
  const FhemtFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final theme = dark ? FhemtTheme.dark() : FhemtTheme.light();
    // sheets / dialogs get their text style from the route above: set it
    return Theme(
      data: theme,
      child: DefaultTextStyle.merge(
        style: theme.textTheme.bodyMedium,
        child: FhemtLook(child: child),
      ),
    );
  }
}
