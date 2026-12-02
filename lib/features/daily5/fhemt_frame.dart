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
    return Theme(
      data: dark ? FhemtTheme.dark() : FhemtTheme.light(),
      child: FhemtLook(child: child),
    );
  }
}
