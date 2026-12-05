import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import 'tokens.dart';

/// The one small "⋯ / Report a mistake" entry on a played question or a
/// card (game levels, episode cards, Daily 5, first match). The sheet with
/// the reasons + the outbox (works offline) is
/// features/cases/report_sheet.dart; this widget only opens it.
class ReportMistakeButton extends StatelessWidget {
  const ReportMistakeButton({super.key, required this.onReport, this.color});

  final VoidCallback onReport;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      key: const ValueKey('report-mistake-menu'),
      tooltip: l10n.reportMistake,
      icon: Icon(Icons.more_horiz_rounded, color: color ?? context.fc.textSoft),
      padding: EdgeInsets.zero,
      onSelected: (_) => onReport(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'report',
          child: Row(
            children: [
              const Icon(Icons.flag_outlined, size: 20),
              const SizedBox(width: 8),
              Flexible(child: Text(l10n.reportMistake)),
            ],
          ),
        ),
      ],
    );
  }
}
