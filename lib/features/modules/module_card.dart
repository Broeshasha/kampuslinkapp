import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../ui/fhemt/tokens.dart'
    show FSubject, FhemtThemeX, subjectForModule;
import '../../data/catalog/catalog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/fhemt/home/v2/subject_art.dart';
import '../../ui/module_look.dart';

/// One module: catalog icon and colour on the icon tile, the UE tag and
/// the progress ring. Tap = open the module page.
class ModuleCard extends StatelessWidget {
  const ModuleCard({
    super.key,
    required this.module,
    this.downloading = false,
    this.catalog,
  });

  final ModuleRow module;
  final bool downloading;

  /// Icon and colour from the catalog (WP17/18-1).
  final CatalogModule? catalog;

  @override
  Widget build(BuildContext context) {
    final kc = context.kc;
    final l10n = AppLocalizations.of(context);
    // bac: the subject's colour + icon (one colour per subject, AA)
    final subject = subjectForModule(module.id);
    final bac = subject != FSubject.general;
    final accent = bac
        ? context.fc.subject(subject)
        : moduleColor(kc, module.id, catalog);
    final total = module.lessonCount;
    final progress = total == 0
        ? 0.0
        : (module.lessonsDone / total).clamp(0.0, 1.0).toDouble();
    final ue = module.ueCategory;
    Widget iconTile(IconData icon) => Container(
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(KRadius.chip),
      ),
      child: Icon(icon, color: accent),
    );
    return Material(
      color: kc.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KRadius.card),
        side: BorderSide(color: kc.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/modules/${module.id}'),
        child: Padding(
          padding: const EdgeInsets.all(KSpace.lg),
          child: Row(
            children: [
              // bac: the subject's chapter pictures, slowly one after the
              // other (founder 16 Dec); no picture yet = the subject's icon
              // tile. University modules: the catalog icon, as before.
              SizedBox.square(
                dimension: 48,
                child: bac
                    ? SubjectArt(
                        key: ValueKey('module-art-${module.id}'),
                        subject: subject,
                        moduleId: module.id,
                        radius: KRadius.chip,
                        small: true,
                        fallback: iconTile(subject.icon),
                      )
                    : iconTile(moduleIcon(catalog?.icon)),
              ),
              const SizedBox(width: KSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ltrName(context, module.name),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: KSpace.xs),
                    Wrap(
                      spacing: KSpace.sm,
                      runSpacing: KSpace.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (ue != null) _Tag(text: ue, color: accent),
                        Text(
                          l10n.lessonsCount(total),
                          style: TextStyle(
                            color: kc.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: KSpace.md),
              _ProgressRing(
                progress: progress,
                color: accent,
                busy: downloading,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.sm, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({
    required this.progress,
    required this.color,
    required this.busy,
  });

  final double progress;
  final Color color;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final percent = '${(progress * 100).round()}%';
    return Semantics(
      label: percent,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: busy ? null : progress,
                strokeWidth: 4,
                color: color,
                backgroundColor: color.withValues(alpha: 0.15),
              ),
            ),
            if (!busy)
              Text(
                percent,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: context.kc.textPrimary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
