import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart' show authControllerProvider;
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'social_api.dart';

/// The rules a student accepts before the first photo (Google Play). The
/// SERVER decides: SQL 204 keeps who accepted which version and when, and
/// note_begin / desk_begin answer "terms" without it. The phone only
/// remembers the yes, so the page does not come back and works offline.
String postRulesKey(String uid) => 'social_rules_v1:$uid';

final postRulesProvider = NotifierProvider<PostRules, bool>(PostRules.new);

/// true = accepted (as far as this phone knows).
class PostRules extends Notifier<bool> {
  String? get _uid => ref.read(authControllerProvider).userId;
  int? _version;

  @override
  bool build() {
    final uid = ref.watch(authControllerProvider.select((a) => a.userId));
    _version = null;
    return uid != null && (ref.watch(sharedPrefsProvider).getBool(postRulesKey(uid)) ?? false);
  }

  Future<void> _yes(String uid) async {
    await ref.read(sharedPrefsProvider).setBool(postRulesKey(uid), true);
    if (ref.mounted && uid == _uid) state = true;
  }

  /// Already accepted on another phone? Also learns the current version.
  Future<SocialAnswer> ask() async {
    final uid = _uid;
    final a = await socialCall(ref.read(socialRpcProvider), 'social_terms');
    if (!ref.mounted || uid == null || uid != _uid) return const SocialAnswer({}, 'signed_out');
    if (a.ok) {
      _version = (a.data['version'] as num?)?.toInt();
      if (a.data['accepted'] == true) await _yes(uid);
    }
    return a;
  }

  /// Nothing is accepted before the server has written it down.
  Future<SocialAnswer> accept() async {
    final uid = _uid;
    if (_version == null) {
      final a = await ask();
      if (!a.ok || (ref.mounted && state)) return a;
    }
    final a = await socialCall(ref.read(socialRpcProvider), 'social_terms_accept', {'p_version': _version});
    if (!ref.mounted || uid == null || uid != _uid) return const SocialAnswer({}, 'signed_out');
    if (a.ok) await _yes(uid);
    if (a.error == 'old_version') _version = null; // changed while the page was open: the next tap asks again
    return a;
  }

  /// The server said "terms": new rules, or a yes it does not know.
  Future<void> refused() async {
    final uid = _uid;
    if (uid != null) await ref.read(sharedPrefsProvider).remove(postRulesKey(uid));
    if (ref.mounted) state = false;
  }
}

/// Passes [a] on; "terms" also brings the rules page back.
Future<SocialAnswer> noteTerms(Ref ref, SocialAnswer a) async {
  if (a.error == 'terms') await ref.read(postRulesProvider.notifier).refused();
  return a;
}
