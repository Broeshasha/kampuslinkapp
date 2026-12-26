import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/home/v2/app_art_scope.dart';
import '../../ui/fhemt/skeleton.dart' show ListSkeleton;
import '../../ui/fhemt/tokens.dart' show FType, FhemtThemeX;
import '../../core/auth/auth_repository.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/errors/failure_mapper.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/catalog/catalog.dart';
import '../../data/db/app_database.dart';
import '../../data/profile/study_level.dart';
import '../../data/providers.dart';
import '../../data/sync/sync_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/max_width.dart';
import '../../ui/states.dart';
import '../../ui/sync_chip.dart';
import '../auth/google_sign_in_button.dart';
import '../channels/channels_entry.dart';
import '../profile/profile_button.dart';
import '../profile/semester_sheet.dart';
import 'module_card.dart';
import 'tech_option_sheet.dart';

/// Modules tab: reads ONLY the local database; pull down = sync.
class ModulesPage extends ConsumerWidget {
  const ModulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isSignedInProvider);
    return Scaffold(
      appBar: AppBar(
        // same name as its tab in the nav bar
        // a tab root: the same title style as Me and Reels (FType.title)
        title: Text(
          FhemtStrings.of(context).tabStudy,
          style: FType.title.copyWith(color: context.fc.text),
        ),
        // channels with their unread badge (only when joined: brief B7)
        // Nav V2: the profile avatar at the end (no Me tab any more)
        actions: const [
          ChannelsEntryButton(),
          SyncChip(),
          ProfileAvatarButton(),
          SizedBox(width: KSpace.xs),
        ],
      ),
      body: signedIn ? const _ModulesBody() : const _SignInPrompt(),
    );
  }
}

class _SignInPrompt extends StatelessWidget {
  const _SignInPrompt();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(KSpace.xl),
      child: MaxWidth(
        child: Column(
          children: [
            const SizedBox(height: KSpace.lg),
            Icon(
              Icons.cloud_download_outlined,
              size: 56,
              color: context.kc.accentText,
            ),
            const SizedBox(height: KSpace.lg),
            Text(
              l10n.signInToSeeModules,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: KSpace.xl),
            const GoogleSignInButton(),
          ],
        ),
      ),
    );
  }
}

class _ModulesBody extends ConsumerWidget {
  const _ModulesBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final modules = ref.watch(visibleModulesProvider);
    final sync = ref.watch(syncControllerProvider);
    final online = ref.watch(isOnlineProvider);
    Future<void> refresh() =>
        ref.read(syncControllerProvider.notifier).syncNow(force: true);
    return modules.when(
      // shimmering rows, not a spinner (premium feel); 5 s rule kept
      loading: () => SlowGuard(
        onRetry: () => ref.invalidate(modulesStreamProvider),
        child: const ListSkeleton(),
      ),
      error: (error, stack) => ErrorView(
        failure: mapError(error),
        onRetry: () => ref.invalidate(modulesStreamProvider),
      ),
      data: (list) {
        if (list.isEmpty) {
          if (sync.running) {
            return SlowGuard(onRetry: refresh, child: const ListSkeleton());
          }
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(
                  height: 420,
                  child: EmptyView(
                    icon: Icons.menu_book_outlined,
                    title: l10n.noModulesTitle,
                    message: online
                        ? l10n.noModulesOnline
                        : l10n.noModulesOffline,
                    actionLabel: l10n.retry,
                    onAction: refresh,
                  ),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: refresh,
          child: _ModuleList(modules: list, downloading: sync.downloading),
        );
      },
    );
  }
}

/// University = FROZEN: "Fhemt is now focused on the bac. Your university
/// content stays available here." Top of the Study tab of a 1.4.0
/// university account; no button, no offer.
class UniversityFrozenNote extends StatelessWidget {
  const UniversityFrozenNote({super.key});

  @override
  Widget build(BuildContext context) {
    final kc = context.kc;
    return Container(
      key: const ValueKey('university-frozen-note'),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        color: kc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
        border: Border.all(color: kc.border),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, color: kc.textSecondary),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Text(
              FhemtStrings.of(context).universityFrozenNote,
              style: TextStyle(color: kc.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleList extends ConsumerWidget {
  const _ModuleList({required this.modules, required this.downloading});

  final List<ModuleRow> modules;
  final Set<int> downloading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final headerStyle = Theme.of(context).textTheme.titleSmall?.copyWith(
      color: context.kc.textSecondary,
      fontWeight: FontWeight.w700,
    );
    // WP17-A: only the current semester's modules reach this list.
    final semester = ref.watch(currentSemesterProvider);
    final catalog = ref.watch(catalogValueProvider);
    final children = <Widget>[
      // University = FROZEN (founder, Dec 2026): a calm note, nothing new
      if (ref.watch(isUniversityProvider))
        const Padding(
          padding: EdgeInsets.only(top: KSpace.lg),
          child: UniversityFrozenNote(),
        ),
      Padding(
        padding: const EdgeInsetsDirectional.only(
          top: KSpace.lg,
          bottom: KSpace.sm,
          start: KSpace.xs,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                semester == null
                    ? l10n.tabModules
                    : l10n.semesterThis(semester),
                style: headerStyle,
              ),
            ),
            TextButton(
              onPressed: () => showStudyLevelSheet(context, ref),
              child: Text(l10n.studyLevelChange),
            ),
          ],
        ),
      ),
      // TM only: asked once, then a small row until the option is chosen
      const TechOptionStudyRow(),
      for (final m in modules)
        Padding(
          padding: const EdgeInsets.only(bottom: KSpace.md),
          child: ModuleCard(
            module: m,
            downloading: downloading.contains(m.id),
            catalog: catalog?.module(m.id),
          ),
        ),
    ];
    // the subjects' chapter pictures on the cards (founder 16 Dec)
    return AppArtScope(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.xxl),
        children: [for (final c in children) MaxWidth(child: c)],
      ),
    );
  }
}
