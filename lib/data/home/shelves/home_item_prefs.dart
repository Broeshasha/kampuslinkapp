import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../../ui/fhemt/models.dart' show asMap, asMaps;
import 'shelf_model.dart';

/// The ⋯ menu's choices and Home's memory, on this phone only:
/// - "Not now": the item is hidden for [notNowFor] (then may come back);
/// - "Save": kept in the Saved shelf (max [maxSaved], newest first);
/// - recent opens: item id -> time (the ranker's "most recently opened").
class HomeItemPrefs {
  const HomeItemPrefs({
    this.hidden = const {},
    this.saved = const [],
    this.opens = const {},
  });

  /// item id -> hidden until.
  final Map<String, DateTime> hidden;
  final List<Map<String, dynamic>> saved;
  final Map<String, DateTime> opens;

  static const notNowFor = Duration(days: 7);
  static const maxSaved = 30;
  static const maxOpens = 60;

  Set<String> hiddenAt(DateTime now) => {
    for (final e in hidden.entries)
      if (e.value.isAfter(now)) e.key,
  };

  bool isSaved(String id) => saved.any((s) => s['id'] == id);

  List<ShelfItem> savedItems(String lang) => [
    for (final j in saved) ?ShelfItem.fromJson(j, lang),
  ];
}

class HomeItemPrefsController extends Notifier<HomeItemPrefs> {
  static const key = 'home_item_prefs';
  SharedPreferences get _prefs => ref.read(sharedPrefsProvider);
  DateTime Function() now = DateTime.now;

  @override
  HomeItemPrefs build() {
    try {
      final v = asMap(jsonDecode(_prefs.getString(key) ?? '{}'));
      Map<String, DateTime> times(Object? m) => {
        for (final e in asMap(m).entries)
          e.key: ?DateTime.tryParse('${e.value}'),
      };
      return HomeItemPrefs(
        hidden: times(v['hidden']),
        saved: asMaps(v['saved']),
        opens: times(v['opens']),
      );
    } catch (_) {
      return const HomeItemPrefs();
    }
  }

  Future<void> _save(HomeItemPrefs p) async {
    state = p;
    String iso(DateTime t) => t.toIso8601String();
    await _prefs.setString(
      key,
      jsonEncode({
        'hidden': {for (final e in p.hidden.entries) e.key: iso(e.value)},
        'saved': p.saved,
        'opens': {for (final e in p.opens.entries) e.key: iso(e.value)},
      }),
    );
  }

  Future<void> notNow(String id) {
    final t = now();
    return _save(
      HomeItemPrefs(
        // expired marks are dropped while we are here
        hidden: {
          for (final e in state.hidden.entries)
            if (e.value.isAfter(t)) e.key: e.value,
          id: t.add(HomeItemPrefs.notNowFor),
        },
        saved: state.saved,
        opens: state.opens,
      ),
    );
  }

  /// Save / un-save [item]. Returns true when it is saved now.
  Future<bool> toggleSaved(ShelfItem item) async {
    final was = state.isSaved(item.id);
    final list = [
      if (!was) item.toJson(),
      for (final s in state.saved)
        if (s['id'] != item.id) s,
    ].take(HomeItemPrefs.maxSaved).toList();
    await _save(
      HomeItemPrefs(hidden: state.hidden, saved: list, opens: state.opens),
    );
    return !was;
  }

  Future<void> opened(String id) {
    final all = {...state.opens, id: now()};
    final keep = all.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return _save(
      HomeItemPrefs(
        hidden: state.hidden,
        saved: state.saved,
        opens: {
          for (final e in keep.take(HomeItemPrefs.maxOpens)) e.key: e.value,
        },
      ),
    );
  }
}

final homeItemPrefsProvider =
    NotifierProvider<HomeItemPrefsController, HomeItemPrefs>(
      HomeItemPrefsController.new,
    );
