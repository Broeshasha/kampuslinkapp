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
  // Nav V2 (founder 16 Dec): Reels is a tab again (the same light swipe
  // cards); /reels stays the full-screen page for one subject / chapter.
  reels('/reels-tab'),
  // Nav V2: never a tab and not a router branch any more. The profile
  // opens from the round avatar at the top of each tab (/profile, a page
  // above the tabs). Kept so old names in nav_tabs are understood.
  me('/profile');

  const AppTab(this.path);

  /// Root location of the tab's branch.
  final String path;

  /// Router branch index of this tab ([me] has none).
  int get branch => index;

  static AppTab? byName(String name) {
    final n = name.trim().toLowerCase();
    for (final t in values) {
      if (t.name == n) return t;
    }
    return null;
  }
}

/// The local default (Nav V2, founder 16 Dec): Home · Study · Reels · Play.
const defaultShellTabs = [AppTab.home, AppTab.study, AppTab.reels, AppTab.play];

/// The app_config key (catalog.config) with the tab list, e.g.
/// ["home","study","reels","play"]. Read from the catalog the phone keeps
/// (no extra server call); a change shows on the next start / sync.
const navTabsKey = 'nav_tabs';

/// Most tabs a phone pill can hold.
const maxShellTabs = 5;

/// The server's tab list -> the tabs to show. Accepts a JSON list
/// (["home","study","reels","play"]) or the same list as a JSON string.
/// Unknown names, repeats and "me" (the avatar now) are ignored; Home is
/// always first; fewer than 2 tabs or anything unreadable = the default.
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
  final rest = <AppTab>[];
  for (final item in v) {
    if (item is! String) continue;
    final t = AppTab.byName(item);
    if (t == null || t == AppTab.home || t == AppTab.me) continue;
    if (!rest.contains(t)) rest.add(t);
  }
  final out = [AppTab.home, ...rest.take(maxShellTabs - 1)];
  return out.length < 2 ? defaultShellTabs : out;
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
