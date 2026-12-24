import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Back; or Home when nothing is under this page (opened by a notification
/// before sign-in finished): the button is never dead.
void backOrHome(BuildContext context) {
  final nav = Navigator.of(context);
  if (nav.canPop()) {
    unawaited(nav.maybePop());
  } else {
    GoRouter.maybeOf(context)?.go('/home');
  }
}
