import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/analytics/analytics.dart';
import '../../core/errors/app_failure.dart';
import '../../core/errors/failure_mapper.dart';
import '../../core/errors/result.dart';
import '../../core/l10n/locale_controller.dart';
import '../../core/theme/tokens.dart';
import '../../data/catalog/catalog.dart';
import '../../data/core_loop/daily5_progress.dart' show bacStreamProvider;
import '../../data/profile/offers.dart';
import '../../data/profile/study_level.dart';
import '../../data/profile/waitlist_check.dart';
import '../../data/providers.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart';
import '../../ui/states.dart';
import '../daily5/fhemt_frame.dart';
import 'onboarding_status.dart';

/// The closed streams this student waits for: the server knows; an older one
/// does not say, then what this phone remembers.
Set<int> waitingStreams(List<BacStream> streams, SharedPreferences prefs) {
  final here = readWaitlist(prefs)?.specialityId;
  return {
    for (final b in streams)
      if (b.waiting ?? (b.id == here)) b.id,
  };
}

/// The server's streams as the pickers show them: its order, its names.
List<StreamChoice> streamChoices(List<BacStream> streams, String lang, {Set<int> waiting = const {}}) => [
  for (final b in streams)
    (code: b.code, label: b.label(lang), icon: b.icon, open: b.active, waiting: !b.active && waiting.contains(b.id)),
];

/// The student's year on the server ('3AS' when it names none).
String bacYearOf(OnboardingOffers? o) => o?.bacYears.firstOrNull?.year ?? '3AS';

/// Saves [stream] (set_bac_profile) and refreshes what depends on it.
/// Used by the onboarding and "change my stream".
Future<Result<void>> saveBacStream(
  ProviderContainer container, {
  required BacStream stream,
  required String year,
  required String language,
  String? username,
}) async {
  final api = container.read(kampusApiProvider);
  if (api == null) return const Err(OfflineFailure());
  final r = await guard(
    () => api.setBacProfile(stream: stream.code, year: year, wilaya: null, language: language, username: username),
  );
  switch (r) {
    case Err(:final failure):
      // closed since the list was read: the next look shows the real list
      if (failure is ValidationFailure && const {'not_offered', 'invalid_stream'}.contains(failure.code)) {
        container.invalidate(onboardingOptionsProvider);
      }
      return Err(failure);
    case Ok():
      await container.read(studyLevelProvider.notifier).save(year, null, bac: true);
      container.invalidate(catalogProvider);
      container.invalidate(meProvider);
      // studies it now: nothing to wait for. (Waiting for another one goes
      // on, the server keeps it: SQL 233.)
      final prefs = container.read(sharedPrefsProvider);
      if (readWaitlist(prefs)?.specialityId == stream.id) await prefs.remove(waitlistKey);
      return const Ok(null);
  }
}

/// "Not open yet": the closed streams, each with «Notify me».
Future<void> showClosedStreams(BuildContext context, WidgetRef ref, OnboardingOffers offers) {
  final lang = FhemtStrings.of(context).lang;
  final streams = [
    for (final b in offers.bacStreams)
      if (!b.active && b.id > 0) (id: b.id, label: b.label(lang)),
  ];
  final prefs = ref.read(sharedPrefsProvider);
  final api = ref.read(studiesApiProvider);
  final container = ProviderScope.containerOf(context, listen: false);
  Analytics.log('onboarding_other_streams', {'n': streams.length});
  return showFSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => FhemtFrame(
      child: OtherStreamsSheet(
        streams: streams,
        waiting: waitingStreams(offers.bacStreams, prefs),
        onNotify: (st) async {
          if (api == null) return false;
          final year = bacYearOf(offers);
          final r = await guard(() => api.joinWaitlist(specialityId: st.id, year: year));
          if (r is! Ok) return false;
          await prefs.setString(
            waitlistKey,
            jsonEncode(WaitlistEntry(specialityId: st.id, year: year, name: st.label).toJson()),
          );
          await prefs.remove(waitlistNotifiedKey);
          unawaited(syncWaitlistCheck(prefs));
          Analytics.log('waitlist_join', {'kind': 'bac'});
          container.invalidate(onboardingOptionsProvider); // the server's own answer
          return true;
        },
      ),
    ),
  );
}

/// Me > "My studies" (bac): another stream. Reads the server's list again
/// each time it opens, so a stream opened today is there without a restart.
Future<void> showChangeStreamSheet(BuildContext context) => showFSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => const FhemtFrame(child: ChangeStreamSheet()),
);

class ChangeStreamSheet extends ConsumerStatefulWidget {
  const ChangeStreamSheet({super.key});

  @override
  ConsumerState<ChangeStreamSheet> createState() => _ChangeStreamSheetState();
}

class _ChangeStreamSheetState extends ConsumerState<ChangeStreamSheet> {
  String? _picked;
  bool _busy = false;
  AppFailure? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(onboardingOptionsProvider);
    });
  }

  Future<void> _save(OnboardingOffers offers) async {
    final stream = offers.bacStreams.where((b) => b.code == _picked && b.active).firstOrNull;
    if (stream == null || _busy) return;
    final container = ProviderScope.containerOf(context, listen: false);
    setState(() {
      _busy = true;
      _failure = null;
    });
    final r = await saveBacStream(
      container,
      stream: stream,
      year: bacYearOf(offers),
      language: Localizations.localeOf(context).languageCode,
    );
    if (!mounted) return;
    switch (r) {
      case Ok():
        Navigator.of(context).pop();
      case Err(:final failure):
        setState(() {
          _busy = false;
          _failure = failure;
          _picked = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final offers = ref.watch(onboardingOffersProvider);
    final mine = ref.watch(bacStreamProvider);
    final o = offers.value;
    final Widget body;
    if (o != null && o.bacStreams.isNotEmpty) {
      final waiting = waitingStreams(o.bacStreams, ref.watch(sharedPrefsProvider));
      final current = _picked?.toLowerCase() ?? mine;
      final changed = _picked != null && _picked!.toLowerCase() != mine;
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final c in streamChoices(o.bacStreams, s.lang, waiting: waiting))
            StreamChoiceTile(
              choice: c,
              selected: c.code.toLowerCase() == current,
              onTap: _busy
                  ? null
                  : c.open
                  ? () => setState(() {
                      _picked = c.code;
                      _failure = null;
                    })
                  : () async {
                      await showClosedStreams(context, ref, o);
                      if (mounted) setState(() {});
                    },
            ),
          if (_failure != null)
            Padding(
              padding: const EdgeInsets.only(bottom: KSpace.sm),
              child: Text(
                s.tryAgainError,
                key: const ValueKey('stream-failed'),
                style: FType.small.copyWith(color: fc.danger),
              ),
            ),
          FilledButton(
            key: const ValueKey('stream-save'),
            onPressed: changed && !_busy ? () => unawaited(_save(o)) : null,
            child: _busy
                ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(s.save),
          ),
        ],
      );
    } else {
      body = SizedBox(height: 260, child: StreamsNotLoaded(offers: offers));
    }
    return Material(
      color: Colors.transparent,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.changeStream, style: FType.title.copyWith(color: fc.text)),
            const SizedBox(height: KSpace.xs),
            Text(s.changeStreamLine, style: FType.body.copyWith(color: fc.textSoft)),
            const SizedBox(height: KSpace.lg),
            body,
          ],
        ),
      ),
    );
  }
}

/// No list from the server and none saved: loading, or words + Try again.
/// Never an invented list of open streams.
class StreamsNotLoaded extends ConsumerWidget {
  const StreamsNotLoaded({super.key, required this.offers});

  final AsyncValue<OnboardingOffers> offers;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void retry() => ref.invalidate(onboardingOptionsProvider);
    if (offers.hasError) return ErrorView(failure: mapError(offers.error!), onRetry: retry);
    if (!offers.hasValue) return LoadingView(onRetry: retry);
    return ErrorView(failure: const ServerFailure('no_streams'), onRetry: retry);
  }
}
