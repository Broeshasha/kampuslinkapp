import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../ui/max_width.dart';
import '../../ui/responsive.dart';

/// Scrollable content + a fixed main button at the bottom (never hidden,
/// never overflowing, centred on tablets).
class OnboardingStepLayout extends StatelessWidget {
  const OnboardingStepLayout({
    super.key,
    required this.items,
    required this.action,
  });

  final List<Widget> items;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: KSpace.xl),
              child: MaxWidth(maxWidth: 560, child: Column(children: items)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KSpace.xl,
              KSpace.sm,
              KSpace.xl,
              KSpace.lg,
            ),
            child: MaxWidth(
              maxWidth: 560,
              // a tiny phone with big text and a long message (e.g. a failed
              // start: message, code, Try again + Google): the button area
              // scrolls instead of overflowing; normal phones: unchanged
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: box.maxHeight.isFinite
                      ? box.maxHeight * 0.7
                      : double.infinity,
                ),
                child: SingleChildScrollView(
                  // wide screens: at most 400 dp, centred
                  child: ResponsiveButtonWidth(
                    child: SizedBox(width: double.infinity, child: action),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
