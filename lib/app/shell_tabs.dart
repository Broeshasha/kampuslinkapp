import 'dart:convert' show jsonDecode;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/catalog/catalog.dart' show catalogValueProvider;

/// Every tab the app knows. The ORDER of this enum is the order of the
/// router branches (StatefulShellRoute): never reorder, only append.
/// The nav bar shows a list of them chosen by the server ([shellTabsProvider]).
enum AppTab {
  home('/home'),
  study('/modules'),
  play('/play'),
  // Reels is a full-screen page now (/reels, Home v2 brief A); this branch
  // only exists so the server can bring the old Reels tab back
  // (nav_tabs = ["home","study","reels","me"]) without a new app.
  reels('/reels-tab'),
  me('/profile');

  const AppTab(this.path);

  /// Root location of the tab's branch.
  final String path;

  /// Router branch index of this tab.
  int get branch => index;

  static AppTab? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final t in values) {
      if (t.name == n) return t;
    }
    return null;
  }
}

/// The local default (Home v2 brief A): Home · Study · Play · Me.
const defaultShellTabs = [AppTab.home, AppTab.study, AppTab.play, AppTab.me];

/// The app_config key (catalog.config) with the tab list.
const navTabsKey = 'nav_tabs';

/// Most tabs a phone pill can hold.
const maxShellTabs = 5;

/// The server's tab list -> the tabs to show. Accepts a JSON list
/// (["home","study","play","me"]) or the same list as a JSON string.
/// Unknown names and repeats are ignored; Home is always first and Me
/// always last; fewer than 3 tabs or anything unreadable = the default.
List<AppTab> parseShellTabs(Object? value) {
  var v = value;
  if (v is String) {
    try {
      v = jsonDecode(v);
    } on FormatException {
      return defaultShellTabs;
    }
  }
  if (v is! List) return defaultShellTabs;
  final middle = <AppTab>[];
  for (final item in v) {
    if (item is! String) continue;
    final t = AppTab.byName(item);
    if (t == null || t == AppTab.home || t == AppTab.me) continue;
    if (!middle.contains(t)) middle.add(t);
  }
  final out = [
    AppTab.home,
    ...middle.take(maxShellTabs - 2),
    AppTab.me,
  ];
  return out.length < 3 ? defaultShellTabs : out;
}

/// The tabs of the nav bar (server list, else the default; offline = the
/// last catalog on the phone, which keeps its config).
final shellTabsProvider = Provider<List<AppTab>>((ref) {
  final config = ref.watch(catalogValueProvider)?.config;
  if (config == null || !config.containsKey(navTabsKey)) {
    return defaultShellTabs;
  }
  return parseShellTabs(config[navTabsKey]);
});
