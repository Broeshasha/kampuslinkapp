import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/shell_tabs.dart';
import 'package:kampuslink/data/catalog/catalog.dart';

ProviderContainer _with(Map<String, dynamic>? config) {
  final c = ProviderContainer(
    overrides: [
      catalogValueProvider.overrideWithValue(
        config == null ? null : Catalog(config: config),
      ),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  // Nav V2 (founder 16 Dec): Home · Study · Reels · Play; Me is the avatar
  const def = [AppTab.home, AppTab.study, AppTab.reels, AppTab.play];

  test('default is Home, Study, Reels, Play (no Me tab)', () {
    expect(defaultShellTabs, def);
    expect(defaultShellTabs, isNot(contains(AppTab.me)));
  });

  test('missing / invalid / offline config = the default', () {
    expect(parseShellTabs(null), def);
    expect(parseShellTabs(42), def);
    expect(parseShellTabs('not json ['), def);
    expect(parseShellTabs(const {'a': 1}), def);
    expect(parseShellTabs(const []), def);
    // Home + Me only = Home alone = too few tabs
    expect(parseShellTabs(const ['home', 'me']), def);
    expect(parseShellTabs(const ['me', 'shop']), def);
    expect(_with(null).read(shellTabsProvider), def);
    expect(_with(const {}).read(shellTabsProvider), def);
    expect(_with(const {'nav_tabs': 'x'}).read(shellTabsProvider), def);
  });

  test('the server list is followed (list or JSON string)', () {
    expect(parseShellTabs(const ['home', 'study', 'reels', 'play']), def);
    expect(parseShellTabs('["home","play","study"]'), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
    ]);
    expect(
      _with(const {
        'nav_tabs': ['home', 'study', 'play', 'reels'],
      }).read(shellTabsProvider),
      [AppTab.home, AppTab.study, AppTab.play, AppTab.reels],
    );
    // two tabs is enough
    expect(parseShellTabs(const ['home', 'study']), [
      AppTab.home,
      AppTab.study,
    ]);
  });

  test('unknown names and Me ignored; Home always first', () {
    expect(parseShellTabs(const ['shop', 'study', 'PLAY', 'video', 'study']), [
      AppTab.home,
      AppTab.study,
      AppTab.play,
    ]);
    // an old server list with Me: Me is the avatar now, never a tab
    expect(parseShellTabs(const ['me', 'play', 'home', 'study']), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
    ]);
    expect(parseShellTabs(const ['home', 'study', 'reels', 'me']), [
      AppTab.home,
      AppTab.study,
      AppTab.reels,
    ]);
    // Home missing from the list: still there, first
    expect(parseShellTabs(const ['reels', 'play']), [
      AppTab.home,
      AppTab.reels,
      AppTab.play,
    ]);
    // non-text items skipped
    expect(parseShellTabs(const ['play', 1, null, 'study']), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
    ]);
  });

  test('at most 5 tabs, never Me', () {
    final t = parseShellTabs(const ['study', 'play', 'reels', 'study', 'me']);
    expect(t, [AppTab.home, AppTab.study, AppTab.play, AppTab.reels]);
    expect(t.length, lessThanOrEqualTo(maxShellTabs));
  });

  test('branch order never changes (router branches)', () {
    expect(
      [for (final t in AppTab.values) t.name],
      ['home', 'study', 'play', 'reels', 'me'],
    );
  });
}
