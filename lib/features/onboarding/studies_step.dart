import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failure_mapper.dart';
import '../../data/profile/offers.dart';
import '../../l10n/app_localizations.dart';
import '../../ui/states.dart';
import 'bac_form.dart';
import 'onboarding_status.dart';

/// Step 3 "Your studies" (old onboarding, p2_onboarding off).
///
/// University = FROZEN (founder, Dec 2026): new and guest students go
/// straight to the bac form; the "University or Bac?" question and the
/// university form are gone. 1.4.0 university accounts never come here
/// (their profile is complete) and keep their content read-only.
class StudiesStep extends ConsumerWidget {
  const StudiesStep({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offers = ref.watch(onboardingOffersProvider);
    void retry() => ref.invalidate(onboardingOptionsProvider);
    if (offers.hasError) {
      return ErrorView(failure: mapError(offers.error!), onRetry: retry);
    }
    if (!offers.hasValue) return const LoadingView();
    final o = offers.requireValue;
    if (o.bacStreams.isEmpty) {
      // a server without bac streams: never a university form instead
      final l10n = AppLocalizations.of(context);
      return EmptyView(
        icon: Icons.cloud_off_rounded,
        title: l10n.errorServer,
        actionLabel: l10n.retry,
        onAction: retry,
      );
    }
    return BacForm(offers: o, onDone: onDone);
  }
}
