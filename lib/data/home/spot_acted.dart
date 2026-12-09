import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;

/// Spotlight slides the student acted on (tapped the button): they do not
/// come back (DESIGN_SPEC 6.1b). Kept on this phone; the last 100 ids.
class SpotActed extends Notifier<Set<String>> {
  static const key = 'spot_acted_v1';
  static const keep = 100;

  @override
  Set<String> build() =>
      (ref.read(sharedPrefsProvider).getStringList(key) ?? const []).toSet();

  Future<void> add(String id) async {
    if (state.contains(id)) return;
    final list = [...state, id];
    final kept = list.length > keep ? list.sublist(list.length - keep) : list;
    state = kept.toSet();
    await ref.read(sharedPrefsProvider).setStringList(key, kept);
  }
}

final spotActedProvider = NotifierProvider<SpotActed, Set<String>>(
  SpotActed.new,
);
