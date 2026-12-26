import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../data/prompts/prompts.dart' show PromptSession;
import '../../data/social/buddy.dart';
import '../../data/social/social_api.dart';
import '../../data/social/social_prefs.dart';
import '../../ui/fhemt/buddy_strings.dart';
import '../../ui/fhemt/haptics.dart';
import '../../ui/fhemt/tokens.dart';
import '../../ui/responsive.dart';
import '../challenge/challenge_share.dart' show challengeShareProvider;
import '../daily5/fhemt_frame.dart';
import '../profile/profile_page.dart' show shownAvatarProvider;
import 'buddy_widgets.dart';

/// A bottom sheet of the social screens: handle, padding, scrolls when the
/// text is big, stays above the keyboard.
Future<T?> showSocialSheet<T>(BuildContext context, Widget child) => showFSheet<T>(
  context: context,
  isScrollControlled: true,
  useRootNavigator: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => FhemtFrame(
    child: SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          KSpace.lg,
          0,
          KSpace.lg,
          KSpace.lg + MediaQuery.viewInsetsOf(sheet).bottom,
        ),
        child: child,
      ),
    ),
  ),
);

/// «Étudie avec un ami»: my code + the link, or a friend's code.
Future<void> showBuddyInvite(BuildContext context) {
  Analytics.log('buddy_invite_open');
  return showSocialSheet<void>(context, const BuddyInviteSheet());
}

class BuddyInviteSheet extends ConsumerStatefulWidget {
  const BuddyInviteSheet({super.key});

  @override
  ConsumerState<BuddyInviteSheet> createState() => _BuddyInviteSheetState();
}

class _BuddyInviteSheetState extends ConsumerState<BuddyInviteSheet> {
  final _input = TextEditingController();
  bool _typing = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  /// A code is made only when the student asks (3 a day), and a code that
  /// still works is shown again.
  Future<void> _create() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final a = await ref.read(buddyProvider.notifier).createInvite();
    if (!mounted) return;
    if (a.ok) Analytics.log('buddy_code_made');
    setState(() {
      _busy = false;
      _error = a.error;
    });
  }

  Future<void> _share(String code) async {
    final s = BuddyStrings.of(context);
    Analytics.log('buddy_code_shared');
    await ref.read(challengeShareProvider)('${s.shareText(code)}\n${buddyLink(code)}', null);
  }

  void _open() {
    final code = cleanBuddyCode(_input.text);
    if (code == null) {
      setState(() => _error = 'bad_code');
      return;
    }
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    unawaited(router.push('/b/$code'));
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    final view = ref.watch(buddyProvider);
    final now = ref.read(socialNowProvider)();
    final code = view.data?.codes.where((c) => c.expiresAt?.isAfter(now) ?? false).firstOrNull;
    final soft = FType.small.copyWith(color: fc.textSoft);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(shape: BoxShape.circle, color: WarmCard.colorOf(fc)),
            child: Icon(Icons.local_fire_department_rounded, size: 40, color: fc.flame),
          ),
        ),
        const SizedBox(height: KSpace.md),
        Text(
          _typing ? s.friendCode : s.inviteTitle,
          textAlign: TextAlign.center,
          style: FType.title.copyWith(color: fc.text),
        ),
        if (!_typing) ...[
          const SizedBox(height: KSpace.xs),
          Text(s.inviteBody, textAlign: TextAlign.center, style: soft),
        ],
        const SizedBox(height: KSpace.lg),
        if (_typing)
          Directionality(
            textDirection: TextDirection.ltr,
            child: TextField(
              key: const ValueKey('buddy-code-field'),
              controller: _input,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              maxLength: 12,
              textAlign: TextAlign.center,
              textCapitalization: TextCapitalization.characters,
              style: FType.title.copyWith(color: fc.text, letterSpacing: 3),
              decoration: const InputDecoration(hintText: 'FH-7K2QXY', counterText: ''),
              onSubmitted: (_) => _open(),
            ),
          )
        else if (code != null)
          Container(
            padding: const EdgeInsets.all(KSpace.lg),
            decoration: BoxDecoration(
              color: fc.surfaceSunken,
              borderRadius: BorderRadius.circular(KRadius.card),
            ),
            child: Column(
              children: [
                Text(s.yourCode, style: soft),
                FittedBox(
                  child: SelectableText(
                    code.code,
                    key: const ValueKey('buddy-code'),
                    textDirection: TextDirection.ltr,
                    style: FType.display.copyWith(color: fc.brandText, letterSpacing: 4),
                  ),
                ),
                Text(s.codeValid, textAlign: TextAlign.center, style: FType.label.copyWith(color: fc.textSoft)),
              ],
            ),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.sm),
            child: Text(
              s.error(_error!),
              key: const ValueKey('buddy-error'),
              textAlign: TextAlign.center,
              style: soft,
            ),
          ),
        const SizedBox(height: KSpace.lg),
        if (_typing)
          BigButton(key: const ValueKey('buddy-code-next'), label: s.next, onTap: _open)
        else if (code != null)
          BigButton(key: const ValueKey('buddy-send'), label: s.sendLink, onTap: () => _share(code.code))
        else
          BigButton(
            key: const ValueKey('buddy-make-code'),
            label: s.makeCode,
            busy: _busy,
            onTap: _create,
          ),
        const SizedBox(height: KSpace.sm),
        if (!_typing)
          OutlinedButton(
            key: const ValueKey('buddy-have-code'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => setState(() {
              _typing = true;
              _error = null;
            }),
            child: Text(s.haveCode, textAlign: TextAlign.center),
          ),
      ],
    );
  }
}

/// «Flamme gardée», a new colour, or the kind «it went out» sheet.
Future<void> showBuddyMoment(BuildContext context, BuddyMoment m) {
  Analytics.log('buddy_moment', {'type': m.type});
  if (m.type != 'broken') Haptics.success();
  return showSocialSheet<void>(context, BuddyMomentSheet(moment: m));
}

class BuddyMomentSheet extends ConsumerWidget {
  const BuddyMomentSheet({super.key, required this.moment});

  final BuddyMoment moment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    final m = moment;
    final out = m.type == 'broken';
    final n = m.type == 'milestone' ? m.n : m.flame;
    final c = buddyFlameColor(fc, out ? 0 : n);
    final (title, body, label, route) = switch (m.type) {
      'milestone' => (s.milestoneTitle(m.n), s.milestoneBody(nextBuddyMilestone(m.n)), s.seeFlame, '/buddies'),
      'broken' => (s.newFlame, s.brokenBody(m.best), s.doDaily5, '/daily5'),
      _ => (s.keptTitle, s.keptBody(m.nickname, m.flame), s.great, null),
    };
    return Column(
      key: ValueKey('buddy-moment-${m.type}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: KSpace.sm),
        Center(
          child: BuddyPairFlame(
            myAvatar: ref.watch(shownAvatarProvider),
            nickname: m.nickname,
            flame: out ? 0 : n,
            size: 100,
            ring: Color.alphaBlend(c.withValues(alpha: 0.16), fc.surfaceRaised),
          ),
        ),
        const SizedBox(height: KSpace.md),
        // the flame that went out: no big 0, the record is in the text
        if (!out)
          Text(
            '$n',
            textAlign: TextAlign.center,
            style: FType.number(44, color: fc.text),
          ),
        const SizedBox(height: KSpace.sm),
        Text(title, textAlign: TextAlign.center, style: FType.title.copyWith(color: fc.text)),
        const SizedBox(height: KSpace.xs),
        Text(body, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
        const SizedBox(height: KSpace.xl),
        BigButton(
          key: const ValueKey('buddy-moment-go'),
          label: label,
          onTap: () {
            final router = GoRouter.maybeOf(context);
            Navigator.of(context).pop();
            if (route != null) unawaited(router?.push(route));
          },
        ),
      ],
    );
  }
}

/// Once per student (server: "asked"): do they want the buddy alerts? Both
/// answers are equal buttons and nothing is on before a yes.
Future<void> askBuddyAlerts(BuildContext context, WidgetRef ref) async {
  final ctl = ref.read(socialPrefsProvider.notifier);
  await ctl.refresh();
  if (!context.mounted) return;
  final p = ref.read(socialPrefsProvider);
  final now = DateTime.now();
  if (!p.loaded || p.asked || PromptSession.usedAt(now)) return; // one automatic sheet per session
  PromptSession.use(now);
  final yes = await showSocialSheet<bool>(context, const _AskAlerts());
  if (yes == null || !context.mounted) return; // closed: asked again another time
  Analytics.log('buddy_alerts', {'on': yes ? 1 : 0});
  await ctl.set({'buddy_nudge': yes, 'buddy_reminder': yes});
}

class _AskAlerts extends StatelessWidget {
  const _AskAlerts();

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = BuddyStrings.of(context);
    Widget button(String label, bool v) => Expanded(
      child: OutlinedButton(
        key: ValueKey('buddy-alerts-${v ? 'yes' : 'no'}'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () => Navigator.of(context).pop(v),
        child: Text(label, textAlign: TextAlign.center),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(Icons.notifications_none_rounded, size: 44, color: fc.brandText),
        const SizedBox(height: KSpace.md),
        Text(s.askTitle, textAlign: TextAlign.center, style: FType.title.copyWith(color: fc.text)),
        const SizedBox(height: KSpace.xs),
        Text(s.askBody, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
        const SizedBox(height: KSpace.xl),
        Row(children: [button(s.no, false), const SizedBox(width: KSpace.md), button(s.yes, true)]),
      ],
    );
  }
}

/// A calm yes / no question (leave, block). true = yes.
Future<bool> askSocial(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
}) async {
  final s = BuddyStrings.of(context);
  return await showSocialSheet<bool>(
        context,
        Builder(
          builder: (sheet) {
            final fc = sheet.fc;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, textAlign: TextAlign.center, style: FType.headline.copyWith(color: fc.text)),
                const SizedBox(height: KSpace.xs),
                Text(body, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.textSoft)),
                const SizedBox(height: KSpace.xl),
                OutlinedButton(
                  key: const ValueKey('social-ask-yes'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    foregroundColor: fc.danger,
                  ),
                  onPressed: () => Navigator.of(sheet).pop(true),
                  child: Text(yes),
                ),
                const SizedBox(height: KSpace.sm),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.of(sheet).pop(false),
                  child: Text(s.cancel),
                ),
              ],
            );
          },
        ),
      ) ??
      false;
}

/// Shows why it did not work, for a second or two.
void showSocialError(BuildContext context, SocialAnswer a) {
  if (a.ok) return;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(BuddyStrings.of(context).error(a.error!))));
}
