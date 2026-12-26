import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/config/phase2_flags.dart';
import '../../core/connectivity/connectivity.dart' show isOnlineProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../data/catalog/catalog.dart' show catalogProvider;
import '../../data/core_loop/core_loop_repository.dart';
import '../../data/core_loop/daily5_progress.dart';
import '../../data/core_loop/streak_info.dart';
import '../../data/sync/sync_controller.dart';
import '../../ui/fhemt/core/core_loop.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/back_or_home.dart';
import '../../ui/states.dart' show LoadingView;
import '../../data/unlock/unlock_stages.dart';
import '../reminders/reminder_slot_prompt.dart';
import '../brain/brain_daily5.dart';
import '../brain/start_here.dart' show FirstLessonButton;
import '../prompts/happy_moment.dart' show maybePromptAfterWin;
import 'fhemt_frame.dart';
import '../cases/report_sheet.dart' show reportPlayedItem;
import '../../ui/fhemt/leave_guard.dart';

/// «تحدي اليوم»: 5 questions, same for everyone in the stream today.
/// Answers are saved one by one (a closed app resumes at the same place);
/// the end sends normal answer ops + daily5_done (offline: queued).
class Daily5Page extends ConsumerStatefulWidget {
  const Daily5Page({super.key});

  @override
  ConsumerState<Daily5Page> createState() => _Daily5PageState();
}

/// The provider container's Ref (personal Daily 5 reads providers after awaits).
final _refProvider = Provider<Ref>((ref) => ref);

/// Surprise freeze shown once per week on this phone.
const surpriseShownKey = 'daily5_surprise_shown_week';

class _Daily5PageState extends ConsumerState<Daily5Page> {
  Future<List<GameQuestion>?>? _load;
  final _clock = Stopwatch();
  bool _surprise = false;
  bool _finishing = false;
  bool _answersSaved = false; // a retry never saves the same answers twice
  bool _doneSaved = false;
  Timer? _prompt;

  @override
  void dispose() {
    _prompt?.cancel();
    super.dispose();
  }

  /// Never another stream's questions: unknown = no questions.
  String? get _stream => ref.read(bacStreamProvider);

  @override
  void initState() {
    super.initState();
    ref.read(daily5ProgressProvider.notifier).checkDay();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load ??= _start();
  }

  /// Loads today's 5 (from the phone when saved; else one download).
  /// (crash fix: the page may be closed while it loads; ref is only used
  /// while mounted)
  Future<List<GameQuestion>?> _start() async {
    final lang = Localizations.localeOf(context).languageCode;
    // opened by a notification: the student's stream may still be loading
    // (else a Maths student would get the Science questions)
    if (ref.read(catalogProvider).isLoading) {
      try {
        await ref.read(catalogProvider.future).timeout(const Duration(seconds: 3));
      } catch (_) {}
      if (!mounted) return null;
    }
    return _loadToday(lang);
  }

  Future<List<GameQuestion>?> _loadToday(String lang) {
    final stream = _stream;
    if (stream == null) return Future.value();
    return ref
        .read(coreLoopRepositoryProvider)
        .loadDaily5(stream, lang)
        .then((qs) {
          if (qs != null &&
              mounted &&
              !ref.read(daily5ProgressProvider).done) {
            _clock.start();
            Analytics.log('daily5_started');
          }
          // Brain V1 stage 2: a file of 15 = this student's 5 (brain on);
          // otherwise (and always while it is off) the file's first 5
          if (qs == null || qs.length <= 5 || !mounted) return qs?.take(5).toList();
          return personalDaily5(_ref, qs);
        });
  }

  Ref get _ref => ref.read(_refProvider);

  /// Try again (offline, or the download took too long).
  void _retry() {
    final next = _start();
    setState(() {
      _load = next;
    });
  }

  Future<void> _finish(List<GameQuestion> qs, List<int> answers) async {
    if (_finishing || !mounted) return;
    _finishing = true;
    _clock.stop();
    // everything from ref BEFORE the first await: the student may leave
    // while the answers are saved (crash fix, builds 15/16)
    final repo = ref.read(coreLoopRepositoryProvider);
    final progress = ref.read(daily5ProgressProvider.notifier);
    final unlock = ref.read(unlockProvider.notifier);
    final stream = _stream;
    final score = [
      for (var i = 0; i < answers.length && i < qs.length; i++)
        if (answers[i] == qs[i].correct) 1,
    ].length;
    try {
      if (!_answersSaved) await repo.recordAnswers(qs, answers);
      _answersSaved = true;
      if (!_doneSaved && stream != null) {
        await repo.recordDaily5Done(
          stream: stream,
          score: score,
          seconds: _clock.elapsed.inSeconds,
        );
      }
      _doneSaved = true;
      await progress.finish(score);
    } catch (error, stack) {
      // phone storage full / busy: "Try again" must work
      appLog.error(error, stack, reason: 'daily5 finish');
      _finishing = false;
      return;
    }
    unawaited(unlock.daily5Done()); // job 7
    Analytics.log('daily5_finished', {'score': score});
    // send now when online; the streak (flame, surprise freeze) follows
    unawaited(_syncThenStreak());
    if (!mounted) return;
    setState(() {});
    // the win first, then at most one small sheet (reminder / Telegram)
    _prompt = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) unawaited(maybePromptAfterWin(context, ref, happy: score >= 4));
    });
  }

  /// Runs after the page may be gone (the student taps Home at once):
  /// every provider is read before the first await and ref is never used
  /// after it (crash fix: "Using ref when a widget is about to or has been
  /// unmounted", builds 15/16). The sync and the streak refresh still run
  /// to the end; only the surprise needs the page.
  Future<void> _syncThenStreak() async {
    if (!mounted) return;
    final sync = ref.read(syncControllerProvider.notifier);
    final streak = ref.read(streakProvider.notifier);
    final prefs = ref.read(sharedPrefsProvider);
    try {
      await sync.syncNow(force: true).timeout(const Duration(seconds: 20));
    } catch (_) {}
    try {
      await streak.refresh();
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final info = ref.read(streakProvider).value;
    if (info == null || !info.surpriseWeek) return;
    final week = _weekKey();
    if (prefs.getString(surpriseShownKey) == week) return;
    await prefs.setString(surpriseShownKey, week);
    if (mounted) setState(() => _surprise = true);
  }

  String _weekKey() {
    final d = DateTime.now().toUtc().add(const Duration(hours: 1));
    final monday = d.subtract(Duration(days: d.weekday - 1));
    return '${monday.year}-${monday.month}-${monday.day}';
  }

  /// The flame goes from "before today" to today's number: if the server
  /// already counted today, that is current - 1 -> current; offline (not
  /// synced yet) current -> current + 1, which the day will give.
  int _streakBefore() {
    final info = ref.watch(streakProvider).value;
    if (info == null) return 0;
    final before = info.todayDone ? info.current - 1 : info.current;
    return before < 0 ? 0 : before;
  }

  Widget _done(int score) => Daily5DoneView(
    score: score,
    streakBefore: _streakBefore(),
    surprise: _surprise,
    reminderSet: remindersOn(ref),
    onHome: () => backOrHome(context),
    onChallenge: ref.watch(phase2FlagsProvider).challenge && ref.watch(unlockProvider).has(3)
        ? () => context.push('/challenge/new')
        : null,
    onReminder: () async {
      await askReminderSlot(context, ref);
      if (mounted) setState(() {});
    },
  );

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final progress = ref.watch(daily5ProgressProvider);
    return FhemtFrame(
      phone: true,
      child: Scaffold(
        body: SafeArea(
          child: FutureBuilder<List<GameQuestion>?>(
            future: _load,
            builder: (context, snap) {
              if (progress.done) return _done(progress.score);
              if (snap.connectionState != ConnectionState.done) {
                // never an endless spinner: 5 s -> words + Try again
                return LoadingView(onRetry: _retry);
              }
              final qs = snap.data;
              if (qs == null || qs.isEmpty) {
                final online = ref.watch(isOnlineProvider);
                return _Unavailable(
                  text: online ? s.daily5NoneToday : s.daily5Offline,
                  icon: online ? Icons.event_busy_rounded : Icons.wifi_off_rounded,
                  onRetry: _retry,
                );
              }
              final given = progress.answers;
              if (given.length >= qs.length) {
                // closed after the last answer: finish now
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _finish(qs, given),
                );
                // polish 5: never an endless spinner while finishing
                return LoadingView(onRetry: () => _finish(qs, given));
              }
              // a back swipe mid-game asks first (answers are kept anyway)
              return LeaveGuard(
                active: true,
                kind: LeaveKind.daily5,
                child: QuizGameView(
                mode: GameMode.daily5,
                questions: qs,
                autoAdvance: false,
                startIndex: given.length,
                initialAnswers: given,
                onAnswer: (i, c) =>
                    ref.read(daily5ProgressProvider.notifier).answer(i, c),
                onAnswers: (answers, _) => _finish(qs, answers),
                onReport: (q) => reportPlayedItem(
                  context,
                  ref,
                  poolId: q.poolId,
                  questionId: q.questionId,
                  lessonId: q.lessonId,
                ),
              ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.text, required this.icon, required this.onRetry});
  final String text;
  final IconData icon;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(FhemtStrings.of(context).tryAgain),
          ),
          const SizedBox(height: 8),
          // never a dead end: a lesson works without the internet too
          const FirstLessonButton(anySubject: true),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => backOrHome(context),
            child: Text(FhemtStrings.of(context).backHome),
          ),
        ],
      ),
    ),
  );
}
