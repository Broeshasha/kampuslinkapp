import 'package:kampuslink/core/theme/palette.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../logging/logger.dart';

/// DEBUG builds only: every warning / error shows as a red strip at the top
/// (no silent failures during a live test). Tap = hide until the next one.
/// Release builds: just [child].
class DebugErrorBanner extends StatelessWidget {
  const DebugErrorBanner({
    super.key,
    required this.child,
    this.enabled = kDebugMode,
  });

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return Stack(
      children: [
        child,
        ValueListenableBuilder<String?>(
          valueListenable: appLog.lastProblem,
          builder: (context, line, _) {
            if (line == null) return const SizedBox.shrink();
            return Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: FPalette.debugRed,
                  child: InkWell(
                    onTap: () => appLog.lastProblem.value = null,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                      child: Text(
                        line.length > 19 ? line.substring(11) : line,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: FPalette.white,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
