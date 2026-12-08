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
  const def = [AppTab.home, AppTab.study, AppTab.play, AppTab.me];

  test('default is Home, Study, Play, Me', () {
    expect(defaultShellTabs, def);
  });

  test('missing / invalid / offline config = the default', () {
    expect(parseShellTabs(null), def);
    expect(parseShellTabs(42), def);
    expect(parseShellTabs('not json ['), def);
    expect(parseShellTabs(const {'a': 1}), def);
    expect(parseShellTabs(const []), def);
    // Home + Me only = too few tabs
    expect(parseShellTabs(const ['home', 'me']), def);
    expect(_with(null).read(shellTabsProvider), def);
    expect(_with(const {}).read(shellTabsProvider), def);
    expect(_with(const {'nav_tabs': 'x'}).read(shellTabsProvider), def);
  });

  test('the server list is followed (list or JSON string)', () {
    expect(parseShellTabs(const ['home', 'study', 'reels', 'me']), [
      AppTab.home,
      AppTab.study,
      AppTab.reels,
      AppTab.me,
    ]);
    expect(parseShellTabs('["home","play","study","me"]'), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
      AppTab.me,
    ]);
    expect(
      _with(const {
        'nav_tabs': ['home', 'study', 'reels', 'me'],
      }).read(shellTabsProvider),
      [AppTab.home, AppTab.study, AppTab.reels, AppTab.me],
    );
  });

  test('unknown names ignored; Home first and Me last always', () {
    expect(parseShellTabs(const ['shop', 'study', 'PLAY', 'video', 'study']), [
      AppTab.home,
      AppTab.study,
      AppTab.play,
      AppTab.me,
    ]);
    expect(parseShellTabs(const ['me', 'play', 'home', 'study']), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
      AppTab.me,
    ]);
    // non-text items skipped
    expect(parseShellTabs(const ['play', 1, null, 'study']), [
      AppTab.home,
      AppTab.play,
      AppTab.study,
      AppTab.me,
    ]);
  });

  test('at most 5 tabs', () {
    final t = parseShellTabs(const ['study', 'play', 'reels', 'study', 'me']);
    expect(t, [AppTab.home, AppTab.study, AppTab.play, AppTab.reels, AppTab.me]);
    expect(t.length, lessThanOrEqualTo(maxShellTabs));
  });

  test('branch order never changes (router branches)', () {
    expect([for (final t in AppTab.values) t.name], [
      'home',
      'study',
      'play',
      'reels',
      'me',
    ]);
  });
}
