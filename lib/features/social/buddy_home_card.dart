import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/theme/tokens.dart';
import '../../data/core_loop/streak_info.dart' show streakProvider;
import '../../data/prompts/prompts.dart' show PromptSession;
import '../../data/social/buddy.dart';
import '../../ui/fhemt/buddy_strings.dart';
import '../../ui/fhemt/tokens.dart';
import 'buddy_sheets.dart';
import 'buddy_widgets.dart';

/// The student closed «Étudie avec un ami» on Home: not shown again.
const buddyInviteHiddenKey = 'buddy_invite_hidden_v1';

/// The pair Home shows: one I can cheer on first, else the biggest flame.
Buddy? homeBuddy(List<Buddy> all) {
  if (all.isEmpty) return null;
  final sorted = [...all]
    ..sort((a, b) {
      final n = (b.canNudge ? 1 : 0) - (a.canNudge ? 1 : 0);
      return n != 0 ? n : b.flame.compareTo(a.flame);
    });
  return sorted.first;
}

/// Home, under the plan (switch social_buddy): ONE card. It also shows the
/// waiting moments (one automatic sheet per session) and asks the server again when the
/// app comes back or today's study is done.
class BuddyHomeCard extends ConsumerStatefulWidget {
  const BuddyHomeCard({super.key});

  @override
  ConsumerState<BuddyHomeCard> createState() => _BuddyHomeCardState();
}

class _BuddyHomeCardState extends ConsumerState<BuddyHomeCard> with WidgetsBindingObserver {
  bool _sheet = false, _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && ref.read(buddyOnProvider)) {
      unawaited(ref.read(buddyProvider.notifier).refresh());
    }
  }

  /// Only over Home itself: never on top of a lesson, a game or a sheet.
  bool get _onTop =>
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      TickerMode.valuesOf(context).enabled &&
      !(Navigator.maybeOf(context, rootNavigator: true)?.canPop() ?? false);

  void _maybeMoment(BuddyView v) {
    final m = v.data?.moments.firstOrNull;
    if (_sheet || !v.fresh || m == null) return;
    _sheet = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // one automatic sheet per session, shared with the reminder and
      // Telegram sheets (happy_moment.dart). It waits, it is not lost.
      final now = DateTime.now();
      if (mounted && _onTop && !PromptSession.usedAt(now)) {
        PromptSession.use(now);
        final ctl = ref.read(buddyProvider.notifier);
        await showBuddyMoment(context, m);
        await ctl.seen(m);
      }
      // the next one waits for the next visit: never 2 sheets in a row
      _sheet = false;
    });
  }

  Future<void> _cheer(Buddy b) async {
    setState(() => _busy = true);
    final a = await ref.read(buddyProvider.notifier).nudge(b.pair);
    if (!mounted) return;
    setState(() => _busy = false);
    if (a.ok) Analytics.log('buddy_nudge');
    showSocialError(context, a);
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(buddyOnProvider)) return const SizedBox.shrink();
    ref.listen(streakProvider.select((s) => s.value?.todayDone ?? false), (was, done) {
      if (done && was != true) unawaited(ref.read(buddyProvider.notifier).refresh(force: true));
    });
    final v = ref.watch(buddyProvider);
    final d = v.data;
    if (d == null) return const SizedBox.shrink();
    _maybeMoment(v);
    final b = homeBuddy(d.buddies);
    final Widget? card = b == null ? _invite(context) : _pair(context, d, b);
    if (card == null) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.fromLTRB(KSpace.lg, 0, KSpace.lg, KSpace.lg), child: card);
  }

  Widget? _invite(BuildContext context) {
    final prefs = ref.read(sharedPrefsProvider);
    if (prefs.getBool(buddyInviteHiddenKey) ?? false) return null;
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    return WarmCard(
      key: const ValueKey('home-buddy-invite'),
      padding: const EdgeInsetsDirectional.fromSTEB(KSpace.lg, KSpace.sm, KSpace.xs, KSpace.sm),
      onTap: () => showBuddyInvite(context),
      child: Row(
        children: [
          Icon(Icons.local_fire_department_rounded, size: 30, color: fc.flame),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.inviteTitle, style: FType.bodyStrong.copyWith(color: fc.text)),
                Text(s.inviteCardLine, style: FType.small.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('home-buddy-hide'),
            tooltip: s.hide,
            onPressed: () async {
              await prefs.setBool(buddyInviteHiddenKey, true);
              if (mounted) setState(() {});
            },
            icon: Icon(Icons.close_rounded, color: fc.textSoft),
          ),
        ],
      ),
    );
  }

  Widget _pair(BuildContext context, BuddyData d, Buddy b) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    final line = b.startsTomorrow
        ? s.startsTomorrow
        : b.checking
        ? s.checking
        : s.todayLine(me: d.meStudied, buddy: b.studied, name: b.nickname);
    return WarmCard(
      key: const ValueKey('home-buddy'),
      onTap: () => context.push('/buddies?p=${b.pair}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.local_fire_department_rounded, size: 30, color: buddyFlameColor(fc, b.flame)),
              const SizedBox(width: KSpace.sm),
              if (b.flame > 0) ...[
                Text('${b.flame}', style: FType.number(26, color: fc.text)),
                const SizedBox(width: KSpace.sm),
              ],
              Expanded(
                child: Text(
                  b.flame > 0 ? s.daysWith(b.flame, b.nickname) : '${s.newFlame} · ${BuddyStrings.nick(b.nickname)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FType.bodyStrong.copyWith(color: fc.text),
                ),
              ),
              if (d.buddies.length > 1)
                Text(
                  '+${d.buddies.length - 1}',
                  textDirection: TextDirection.ltr,
                  style: FType.label.copyWith(color: fc.textSoft),
                ),
            ],
          ),
          const SizedBox(height: KSpace.xs),
          Row(
            children: [
              Expanded(
                child: Text(line, style: FType.small.copyWith(color: fc.textSoft)),
              ),
              if (b.canNudge || b.nudged)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: KSpace.sm),
                    child: OutlinedButton(
                      key: const ValueKey('home-buddy-cheer'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                      onPressed: b.canNudge && !_busy ? () => _cheer(b) : null,
                      child: Text(b.nudged ? s.cheered : s.cheer, maxLines: 2, textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
