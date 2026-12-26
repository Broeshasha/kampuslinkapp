import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/theme/tokens.dart';
import '../../core/util/open_link.dart';
import '../../data/prompts/prompts.dart' show PromptSession;
import '../../data/social/desk.dart' show deskOnProvider;
import '../../data/social/notes.dart' show notesPublicProvider;
import '../../data/social/post_rules.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'buddy_widgets.dart' show BigButton;

/// Google Play: a student accepts the rules BEFORE the first photo, note or
/// desk, public or private. Shown once, before the camera even starts. While
/// nothing can be seen by others, the text speaks about private notes only;
/// opening the public parts asks again (social.terms_version + 1).
class PostRulesGate extends ConsumerStatefulWidget {
  const PostRulesGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PostRulesGate> createState() => _PostRulesGateState();
}

class _PostRulesGateState extends ConsumerState<PostRulesGate> {
  static final _terms = Uri.parse('https://site.kampus-link.com/terms');
  static final _guidelines = Uri.parse('https://site.kampus-link.com/community-guidelines');

  /// Asking the server if this student already said yes (a new phone).
  bool _asking = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (ref.read(postRulesProvider)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await ref.read(postRulesProvider.notifier).ask();
      if (!mounted) return;
      if (!ref.read(postRulesProvider)) PromptSession.noteShown(); // no Play rating the same day
      setState(() => _asking = false);
    });
  }

  Future<void> _yes() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final a = await ref.read(postRulesProvider.notifier).accept();
    if (a.ok) unawaited(Analytics.log('social_rules_ok'));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = a.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(postRulesProvider)) return widget.child;
    final shared = ref.watch(notesPublicProvider) || ref.watch(deskOnProvider);
    return FhemtFrame(
      phone: true,
      child: Builder(
        builder: (context) {
          final fc = context.fc;
          final s = NotesStrings.of(context);
          Widget link(String id, String label, Uri uri) => TextButton(
            key: ValueKey(id),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => openLink(uri),
            child: Text(label, textAlign: TextAlign.center, style: FType.small.copyWith(color: fc.brandText)),
          );
          return Scaffold(
            // always in sight, also on a small phone with big letters
            bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.sm, KSpace.lg, KSpace.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: KSpace.sm),
                        child: Text(
                          s.error(_error!),
                          key: const ValueKey('rules-error'),
                          textAlign: TextAlign.center,
                          style: FType.small.copyWith(color: fc.danger),
                        ),
                      ),
                    BigButton(key: const ValueKey('rules-yes'), label: s.rulesYes, busy: _asking || _busy, onTap: _yes),
                  ],
                ),
              ),
            ),
            body: SafeArea(
              child: ListView(
                key: const ValueKey('post-rules'),
                padding: const EdgeInsets.all(KSpace.lg),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: IconButton(
                      key: const ValueKey('rules-close'),
                      icon: Icon(Icons.close_rounded, color: fc.text),
                      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                      onPressed: () => context.canPop() ? context.pop() : context.go('/home'),
                    ),
                  ),
                  const SizedBox(height: KSpace.sm),
                  Text(s.rulesTitle, style: FType.title.copyWith(color: fc.text)),
                  const SizedBox(height: KSpace.lg),
                  for (final (icon, text) in [
                    (Icons.menu_book_rounded, shared ? s.ruleMine : s.ruleMinePrivate),
                    (Icons.no_photography_outlined, s.ruleNoFace),
                    (Icons.favorite_border_rounded, s.ruleKind),
                    shared ? (Icons.flag_outlined, s.ruleRemoved) : (Icons.lock_outline_rounded, s.rulePrivate),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: KSpace.lg),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(icon, color: fc.brandText),
                          const SizedBox(width: KSpace.md),
                          Expanded(child: Text(text, style: FType.body.copyWith(color: fc.text))),
                        ],
                      ),
                    ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    children: [
                      link('rules-guidelines', s.guidelinesLink, _guidelines),
                      link('rules-terms', s.termsLink, _terms),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
