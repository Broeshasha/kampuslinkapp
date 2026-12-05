import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/connectivity/connectivity.dart';
import '../../data/reels/reels_source.dart';
import '../../ui/fhemt/reels/reels_models.dart';
import '../../ui/fhemt/reels/reels_view.dart';
import '../../ui/fhemt/shell_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/states.dart';
import '../daily5/fhemt_frame.dart';
import '../home/study_activity.dart';

/// The Reels tab (Phase 2) before the videos exist: real cards and
/// questions from the phone, never an empty screen.
class ReelsPage extends ConsumerWidget {
  const ReelsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = Localizations.localeOf(context).languageCode;
    final s = ShellStrings.of(context);
    final async = ref.watch(reelsProvider(lang));
    final online = ref.watch(isOnlineProvider);
    final Widget body = switch (async) {
      AsyncValue(:final value?) when value.isNotEmpty => StudyActivity(
        child: ReelsView(
          items: [
            ...value,
            // the honest end of the feed: no endless repeats
            ReelItem(
              id: 'end',
              kind: ReelKind.fact,
              subject: FSubject.general,
              data: {'text': s.reelsEnd},
            ),
          ],
          net: online ? Net.wifi : Net.offline,
        ),
      ),
      AsyncValue(:final value?) when value.isEmpty => const ReelsEmpty(),
      AsyncValue(hasError: true) => const ReelsEmpty(),
      _ => LoadingView(onRetry: () => ref.invalidate(reelsProvider(lang))),
    };
    return FhemtFrame(child: Scaffold(body: body));
  }
}

/// Nothing on the phone yet (new student, nothing downloaded): one calm
/// card that leads to Study.
class ReelsEmpty extends StatelessWidget {
  const ReelsEmpty({super.key});

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = ShellStrings.of(context);
    return SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.video_library_outlined, size: 56, color: fc.brand),
              const SizedBox(height: 16),
              Text(
                s.reelsEmptyTitle,
                textAlign: TextAlign.center,
                style: FType.title.copyWith(color: fc.text),
              ),
              const SizedBox(height: 8),
              Text(
                s.reelsEmptyBody,
                textAlign: TextAlign.center,
                style: FType.body.copyWith(color: fc.textSoft),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => context.go('/modules'),
                icon: const Icon(Icons.menu_book_rounded),
                label: Text(s.goStudy),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
