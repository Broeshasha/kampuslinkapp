import 'package:flutter/widgets.dart';

import '../core/theme/tokens.dart';
import 'responsive.dart';

/// Keeps reading content at a comfortable width on tablets and web,
/// centred; on phones it simply fills the width. The older name of
/// [MaxWidthBox] (lib/ui/responsive.dart) with the reading width.
class MaxWidth extends StatelessWidget {
  const MaxWidth({
    super.key,
    required this.child,
    this.maxWidth = KBreakpoints.readingMaxWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) =>
      MaxWidthBox(maxWidth: maxWidth, child: child);
}
