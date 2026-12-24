import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics/analytics.dart';
import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/theme/tokens.dart';
import '../../core/util/open_link.dart';
import '../../ui/fhemt/notes_strings.dart';
import '../../ui/fhemt/tokens.dart';
import '../daily5/fhemt_frame.dart';
import 'buddy_widgets.dart' show BigButton;

/// One yes per account. Change v1 when the rules change in an important way.
String postRulesKey(String uid) => 'social_rules_v1:$uid';

/// Google Play: a student accepts the rules BEFORE the first photo, note or
/// desk, public or private. Shown once, before the camera even starts.
class PostRulesGate extends ConsumerStatefulWidget {
  const PostRulesGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PostRulesGate> createState() => _PostRulesGateState();
}

class _PostRulesGateState extends ConsumerState<PostRulesGate> {
  static final _terms = Uri.parse('https://kampus-link.com/terms.html');
  static final _guidelines = Uri.parse('https://kampus-link.com/community-guidelines.html');

  Future<void> _yes(String key) async {
    await ref.read(sharedPrefsProvider).setBool(key, true);
    unawaited(Analytics.log('social_rules_ok'));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final key = postRulesKey(ref.watch(authControllerProvider.select((a) => a.userId)) ?? '');
    if (ref.watch(sharedPrefsProvider).getBool(key) ?? false) return widget.child;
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
                    (Icons.menu_book_rounded, s.ruleMine),
                    (Icons.no_photography_outlined, s.ruleNoFace),
                    (Icons.favorite_border_rounded, s.ruleKind),
                    (Icons.flag_outlined, s.ruleRemoved),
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
                  const SizedBox(height: KSpace.sm),
                  BigButton(key: const ValueKey('rules-yes'), label: s.rulesYes, onTap: () => _yes(key)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
