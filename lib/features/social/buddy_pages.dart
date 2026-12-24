import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/open_link.dart';
import '../../data/social/buddy.dart';
import '../../ui/fhemt/buddy_strings.dart';
import '../../ui/fhemt/fhemt_strings.dart';
import '../../ui/fhemt/me/me_view.dart' show FhemtAvatar;
import '../../ui/fhemt/tokens.dart';
import '../../ui/max_width.dart';
import '../daily5/fhemt_frame.dart';
import '../daily5/fhemt_home_page.dart' show weekLabelsMonFirst;
import '../profile/profile_page.dart' show avatarFor, shownAvatarProvider;
import 'buddy_sheets.dart';
import 'buddy_widgets.dart';

void _back(BuildContext context) => context.canPop() ? context.pop() : context.go('/home');

/// The Study Buddy page (/buddies, ?p=pair): one tab per buddy, the common
/// flame, this week, today, «Encourager», «Quitter».
class BuddyPage extends ConsumerStatefulWidget {
  const BuddyPage({super.key, this.pair});

  final String? pair;

  @override
  ConsumerState<BuddyPage> createState() => _BuddyPageState();
}

class _BuddyPageState extends ConsumerState<BuddyPage> {
  late String? _pair = widget.pair;
  bool _busy = false, _asked = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted && ref.read(buddyOnProvider)) {
        unawaited(ref.read(buddyProvider.notifier).refresh(force: true));
      }
    });
  }

  void _maybeAsk(BuddyView v) {
    if (_asked || !v.fresh || v.data!.buddies.isEmpty) return;
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(askBuddyAlerts(context, ref));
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

  Future<void> _end(Buddy b, {required bool block}) async {
    final s = BuddyStrings.of(context);
    final yes = await askSocial(
      context,
      title: block ? s.blockAsk(b.nickname) : s.leaveAsk(b.nickname),
      body: block ? s.blockBody : s.leaveBody,
      yes: block ? s.block : s.leave,
    );
    if (!yes || !mounted) return;
    final ctl = ref.read(buddyProvider.notifier);
    final a = await (block ? ctl.block(b.pair) : ctl.leave(b.pair));
    if (a.ok) {
      if (block) {
        Analytics.log('buddy_block');
      } else {
        Analytics.log('buddy_leave');
      }
    }
    if (!mounted) return;
    setState(() => _pair = null);
    showSocialError(context, a);
  }

  @override
  Widget build(BuildContext context) {
    final s = BuddyStrings.of(context);
    final v = ref.watch(buddyProvider);
    final on = ref.watch(buddyOnProvider);
    final list = v.data?.buddies ?? const <Buddy>[];
    final b = list.where((x) => x.pair == _pair).firstOrNull ?? list.firstOrNull;
    if (on && v.data != null) _maybeAsk(v);
    return FhemtFrame(
      child: Builder(
        builder: (context) {
          final fc = context.fc;
          return Scaffold(
            appBar: AppBar(
              backgroundColor: fc.bg,
              leading: BackButton(onPressed: () => _back(context)),
              title: Text(s.title),
              actions: [
                if (b != null)
                  PopupMenuButton<String>(
                    key: const ValueKey('buddy-more'),
                    tooltip: s.more,
                    onSelected: (x) => _end(b, block: x == 'block'),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'leave', child: Text(s.leave)),
                      PopupMenuItem(value: 'block', child: Text(s.block)),
                    ],
                  ),
              ],
            ),
            body: SafeArea(
              child: MaxWidth(
                maxWidth: KBreakpoints.formMaxWidth,
                child: b == null ? _empty(context, on, v) : _body(context, v.data!, b),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _empty(BuildContext context, bool on, BuddyView v) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    if (on && v.data == null && v.error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final problem = !on ? s.needAccount : v.data == null ? s.error(v.error!) : null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          children: [
            Icon(Icons.local_fire_department_rounded, size: 64, color: fc.flame),
            const SizedBox(height: KSpace.md),
            Text(
              problem == null ? s.none : s.title,
              textAlign: TextAlign.center,
              style: FType.title.copyWith(color: fc.text),
            ),
            const SizedBox(height: KSpace.xs),
            Text(
              problem ?? s.inviteBody,
              textAlign: TextAlign.center,
              style: FType.body.copyWith(color: fc.textSoft),
            ),
            const SizedBox(height: KSpace.xl),
            if (problem == null)
              BigButton(label: s.addFriend, onTap: () => showBuddyInvite(context))
            else if (on)
              OutlinedButton(
                onPressed: () => ref.read(buddyProvider.notifier).refresh(force: true),
                child: Text(FhemtStrings.of(context).retry),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BuddyData d, Buddy b) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    final soft = FType.small.copyWith(color: fc.textSoft);
    final status = b.startsTomorrow
        ? s.startsTomorrow
        : b.checking
        ? s.checking
        : s.todayLine(me: d.meStudied, buddy: b.studied, name: b.nickname);
    final (String label, VoidCallback? tap) = b.bothToday || (d.meStudied && b.studied)
        ? (s.allDone, null)
        : b.nudged
        ? (s.cheered, null)
        : b.canNudge
        ? (s.cheerName(b.nickname), () => _cheer(b))
        : (s.doDaily5, () => context.push('/daily5'));
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.lg),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final x in d.buddies)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: KSpace.sm),
                        child: ChoiceChip(
                          key: ValueKey('buddy-tab-${x.pair}'),
                          label: Text(x.nickname, textDirection: TextDirection.ltr),
                          selected: x.pair == b.pair,
                          onSelected: (_) => setState(() => _pair = x.pair),
                        ),
                      ),
                    if (!d.full)
                      IconButton(
                        key: const ValueKey('buddy-add'),
                        tooltip: s.addFriend,
                        onPressed: () => showBuddyInvite(context),
                        icon: Icon(Icons.add_rounded, color: fc.brandText),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: KSpace.md),
              WarmCard(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg, vertical: KSpace.xl),
                child: Column(
                  children: [
                    BuddyPairFlame(
                      myAvatar: ref.watch(shownAvatarProvider),
                      nickname: b.nickname,
                      flame: b.flame,
                    ),
                    const SizedBox(height: KSpace.sm),
                    if (b.flame > 0) ...[
                      Text(
                        '${b.flame}',
                        key: const ValueKey('buddy-flame'),
                        style: FType.number(40, color: fc.text),
                      ),
                      Text.rich(
                        TextSpan(
                          text: s.together(b.flame),
                          children: [
                            TextSpan(
                              text: BuddyStrings.nick(b.nickname),
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                        textAlign: TextAlign.center,
                        style: FType.body.copyWith(color: fc.text),
                      ),
                    ] else
                      Text(
                        '${s.newFlame} · ${BuddyStrings.nick(b.nickname)}',
                        textAlign: TextAlign.center,
                        style: FType.headline.copyWith(color: fc.text),
                      ),
                    Text(
                      [s.restLine(b.restUsed), if (b.best > b.flame) s.record(b.best)].join('\n'),
                      textAlign: TextAlign.center,
                      style: soft,
                    ),
                  ],
                ),
              ),
              if (b.week.length == 7 && !b.startsTomorrow) ...[
                const SizedBox(height: KSpace.lg),
                Text(s.thisWeek, style: FType.headline.copyWith(color: fc.text)),
                const SizedBox(height: KSpace.sm),
                _Week(days: b.week, lang: s.lang),
                const SizedBox(height: KSpace.sm),
                Text(s.weekLegend, style: FType.label.copyWith(color: fc.textSoft)),
              ],
              const SizedBox(height: KSpace.lg),
              Container(
                padding: const EdgeInsets.all(KSpace.lg),
                decoration: BoxDecoration(
                  color: fc.surface,
                  borderRadius: BorderRadius.circular(KRadius.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(s.today, style: FType.bodyStrong.copyWith(color: fc.text)),
                    Text(status, key: const ValueKey('buddy-today'), style: soft),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.sm),
          child: Column(
            children: [
              BigButton(key: const ValueKey('buddy-main'), label: label, busy: _busy, onTap: tap),
              if (b.canNudge)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.xs),
                  child: Text(
                    s.cheerHint,
                    textAlign: TextAlign.center,
                    style: FType.label.copyWith(color: fc.textSoft),
                  ),
                ),
              TextButton(
                key: const ValueKey('buddy-leave'),
                style: TextButton.styleFrom(
                  foregroundColor: fc.danger,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => _end(b, block: false),
                child: Text(s.leave),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Week extends StatelessWidget {
  const _Week({required this.days, required this.lang});

  final List<String> days;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    final names = weekLabelsMonFirst(lang);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: KSpace.sm, vertical: KSpace.md),
      decoration: BoxDecoration(
        color: fc.surface,
        borderRadius: BorderRadius.circular(KRadius.card),
      ),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Semantics(
                label: '${names[i]} ${s.weekDay(days[i])}',
                excludeSemantics: true,
                child: Column(
                  children: [
                    _Day(code: days[i]),
                    const SizedBox(height: KSpace.xs),
                    Text(names[i], style: FType.caption.copyWith(color: fc.textSoft)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final (Color? fill, IconData? icon) = switch (code) {
      'both' => (fc.spark, Icons.check_rounded),
      'one' => (fc.textFaint.withValues(alpha: 0.45), null),
      'rest' => (fc.ice, Icons.ac_unit_rounded),
      'pause' => (fc.surfaceSunken, Icons.pause_rounded),
      _ => (null, null),
    };
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(KRadius.chip),
        border: fill != null
            ? null
            : Border.all(color: code == 'today' ? fc.spark : fc.hairline, width: 1.5),
      ),
      child: icon == null
          ? null
          : Icon(
              icon,
              size: 18,
              color: code == 'pause' ? fc.textSoft : FhemtColors.onColor(fill!),
            ),
    );
  }
}

/// A friend's invitation (/b/CODE): who, their stream, the 3 rules and
/// exactly what each one sees. Nothing happens before «Accepter».
class BuddyJoinPage extends ConsumerStatefulWidget {
  const BuddyJoinPage({super.key, required this.code});

  final String code;

  @override
  ConsumerState<BuddyJoinPage> createState() => _BuddyJoinPageState();
}

class _BuddyJoinPageState extends ConsumerState<BuddyJoinPage> {
  Map<String, dynamic>? _who;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _error = null);
    if (!ref.read(buddyOnProvider)) {
      setState(() => _error = 'guest');
      return;
    }
    final a = await ref.read(buddyProvider.notifier).preview(widget.code);
    if (!mounted) return;
    setState(() {
      _who = a.ok ? a.data : null;
      _error = a.error;
    });
  }

  Future<void> _accept() async {
    setState(() => _busy = true);
    final a = await ref.read(buddyProvider.notifier).accept(widget.code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!a.ok) {
      if (a.error == 'offline') {
        showSocialError(context, a); // the page stays: tap again
      } else {
        setState(() => _error = a.error);
      }
      return;
    }
    Analytics.log('buddy_accept');
    context.pushReplacement('/buddies?p=${a.data['pair']}');
  }

  @override
  Widget build(BuildContext context) {
    final s = BuddyStrings.of(context);
    return FhemtFrame(
      child: Builder(
        builder: (context) {
          final fc = context.fc;
          final who = _who;
          return Scaffold(
            body: SafeArea(
              child: MaxWidth(
                maxWidth: KBreakpoints.formMaxWidth,
                child: _error != null
                    ? _problem(context)
                    : who == null
                    ? const Center(child: CircularProgressIndicator())
                    : Column(
                        children: [
                          Expanded(child: _text(context, '${who['nickname'] ?? ''}', who['stream'] as String?)),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.lg),
                            child: Column(
                              children: [
                                BigButton(
                                  key: const ValueKey('buddy-accept'),
                                  label: s.accept,
                                  busy: _busy,
                                  onTap: _accept,
                                ),
                                const SizedBox(height: KSpace.sm),
                                OutlinedButton(
                                  key: const ValueKey('buddy-not-now'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(48),
                                    backgroundColor: fc.surface,
                                  ),
                                  onPressed: () => _back(context),
                                  child: Text(s.notNow),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _problem(BuildContext context) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(KSpace.xl),
        child: Column(
          children: [
            Icon(Icons.local_fire_department_outlined, size: 64, color: fc.textFaint),
            const SizedBox(height: KSpace.md),
            Text(
              s.error(_error!),
              key: const ValueKey('buddy-join-error'),
              textAlign: TextAlign.center,
              style: FType.body.copyWith(color: fc.text),
            ),
            const SizedBox(height: KSpace.xl),
            if (_error == 'offline') ...[
              BigButton(label: FhemtStrings.of(context).retry, onTap: _load),
              const SizedBox(height: KSpace.sm),
            ],
            TextButton(onPressed: () => _back(context), child: Text(FhemtStrings.of(context).backHome)),
          ],
        ),
      ),
    );
  }

  Widget _text(BuildContext context, String nick, String? stream) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(KSpace.xl, KSpace.xxl, KSpace.xl, KSpace.lg),
      children: [
        Center(child: FhemtAvatar(id: avatarFor(nick), size: 96)),
        const SizedBox(height: KSpace.lg),
        Text(s.wants(nick), textAlign: TextAlign.center, style: FType.title.copyWith(color: fc.text)),
        const SizedBox(height: KSpace.xs),
        Text(
          [?s.stream(stream), s.promo].join(' · '),
          textAlign: TextAlign.center,
          style: FType.small.copyWith(color: fc.textSoft),
        ),
        const SizedBox(height: KSpace.xl),
        Container(
          padding: const EdgeInsets.all(KSpace.lg),
          decoration: BoxDecoration(color: fc.surface, borderRadius: BorderRadius.circular(KRadius.card)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(s.how, style: FType.bodyStrong.copyWith(color: fc.text)),
              for (final (i, r) in s.rules.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: KSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: fc.tint(fc.brand, 0.14),
                        child: Text('${i + 1}', style: FType.label.copyWith(color: fc.brandText)),
                      ),
                      const SizedBox(width: KSpace.md),
                      Expanded(child: Text(r, style: FType.small.copyWith(color: fc.text))),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: KSpace.md),
        Container(
          padding: const EdgeInsets.all(KSpace.lg),
          decoration: BoxDecoration(
            color: fc.surfaceSunken,
            borderRadius: BorderRadius.circular(KRadius.button),
          ),
          child: Text(s.sees(nick), style: FType.small.copyWith(color: fc.textSoft)),
        ),
      ],
    );
  }
}

/// kampus-link.com/b/CODE on the website (a friend without the app): the code
/// and Google Play. No name here: the page is public.
class BuddyWebPage extends StatelessWidget {
  const BuddyWebPage({super.key, required this.code});

  final String code;

  static Uri playUrl(String code) => Uri.parse(
    'https://play.google.com/store/apps/details?id=com.kampuslink.kampuslink'
    '&referrer=${Uri.encodeComponent('buddy=$code')}',
  );

  @override
  Widget build(BuildContext context) {
    final s = BuddyStrings.of(context);
    return FhemtFrame(
      phone: true,
      child: Builder(
        builder: (context) {
          final fc = context.fc;
          return Scaffold(
            body: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(KSpace.xl),
                child: Column(
                  children: [
                    Text('فهمت · Fhemt', style: FType.title.copyWith(color: fc.text)),
                    const SizedBox(height: KSpace.xl),
                    Icon(Icons.local_fire_department_rounded, size: 64, color: fc.flame),
                    const SizedBox(height: KSpace.md),
                    Text(
                      s.webTitle,
                      textAlign: TextAlign.center,
                      style: FType.headline.copyWith(color: fc.text),
                    ),
                    const SizedBox(height: KSpace.lg),
                    SelectableText(
                      'FH-$code',
                      textDirection: TextDirection.ltr,
                      style: FType.display.copyWith(color: fc.brandText, letterSpacing: 4),
                    ),
                    Text(s.codeValid, style: FType.small.copyWith(color: fc.textSoft)),
                    const SizedBox(height: KSpace.xl),
                    BigButton(label: s.getApp, onTap: () => openLink(playUrl(code))),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
