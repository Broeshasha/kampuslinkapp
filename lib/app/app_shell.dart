import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import '../ui/fhemt/haptics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../features/daily5/fhemt_frame.dart';
import '../features/play/resume_bar.dart';
import '../ui/fhemt/fhemt_strings.dart';
import '../ui/fhemt/nav_bar.dart';
import '../ui/fhemt/tokens.dart' show FhemtThemeX;
import '../ui/responsive.dart';
import '../ui/storage_banner.dart';
import 'home_live_signal.dart';
import 'shell_tabs.dart';

/// How many pages are stacked in one tab's navigator. A tab shows the nav
/// bar only on its first page: a module, a map, a settings page... pushed
/// on top of it are full screen with their own back arrow (founder,
/// build 15). Popups (sheets, dialogs) do not count.
class TabDepthObserver extends NavigatorObserver {
  final ValueNotifier<int> depth = ValueNotifier<int>(0);
  final List<Route<dynamic>> _pages = [];
  bool _scheduled = false;

  void _track(Route<dynamic>? add, Route<dynamic>? remove) {
    if (remove != null) _pages.remove(remove);
    if (add is PageRoute && !_pages.contains(add)) _pages.add(add);
    // Navigator reports while it builds: publish after the frame
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _scheduled = false;
        _pages.removeWhere((r) => !r.isActive);
        depth.value = _pages.length;
      })
      ..ensureVisualUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(route, null);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(null, route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _track(null, route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _track(newRoute, oldRoute);
}

/// One observer per tab, kept for the life of the router.
class ShellObservers {
  final tabs = List.generate(
    AppTab.values.length,
    (_) => TabDepthObserver(),
  );

  /// true = the current tab shows a page above its root: no nav bar.
  bool fullScreen(int tab) => tabs[tab].depth.value > 1;
}

/// The tab frame (Nav V2, founder 16 Dec): Home / Study / Reels / Play by
/// default, the list itself from the server (nav_tabs, [shellTabsProvider]).
/// No Me tab: the profile opens from the avatar at the top of each tab.
/// compact (<600): the floating Fhemt pill (icons, the active tab named)
/// with the resume bar above it. medium: rail with labels. expanded
/// (>=840): extended rail.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.observers,
  });

  final StatefulNavigationShell navigationShell;
  final ShellObservers observers;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _hide = NavHideController();

  StatefulNavigationShell get _shell => widget.navigationShell;

  @override
  void dispose() {
    _hide.dispose();
    super.dispose();
  }

  /// [branch] = AppTab.branch (router branch index).
  void _go(int branch) {
    _hide.show();
    _shell.goBranch(branch, initialLocation: branch == _shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final visible = ref.watch(shellTabsProvider);
    final tabs = fhemtTabs(s, visible);
    // position of the current branch in the visible list (-1: a tab the
    // server does not list any more, e.g. opened by a link)
    final selected = visible.indexWhere(
      (t) => t.branch == _shell.currentIndex,
    );
    void goVisible(int i) => _go(visible[i].branch);
    final depth = widget.observers.tabs[_shell.currentIndex].depth;
    // Nav V2: on the Reels tab the cards are on screen: no «Continue cards»
    final onReels = _shell.currentIndex == AppTab.reels.branch;
    // Android Back on the first page of Study / Reels / Play: Home first,
    // then (on Home) the app closes as usual. Pages inside a tab pop first.
    final homeListed = visible.any((t) => t.branch == AppTab.home.branch);
    final onHome = _shell.currentIndex == AppTab.home.branch;
    return PopScope(
      canPop: onHome || !homeListed,
      onPopInvokedWithResult: (did, _) {
        if (!did) _go(AppTab.home.branch);
      },
      child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < KBreakpoints.medium) {
          return ValueListenableBuilder<int>(
            valueListenable: depth,
            builder: (context, _, _) {
              final full = widget.observers.fullScreen(_shell.currentIndex);
              final home = _shell.currentIndex == AppTab.home.branch;
              return Scaffold(
                // Home runs behind the floating pill (as before).
                extendBody: !full && home,
                body: NotificationListener<ScrollNotification>(
                  // Home: the pill hides on scroll down, back on scroll up
                  // (other tabs keep it: they do not run behind it)
                  onNotification: (n) => home ? _hide.handle(n) : false,
                  child: _shell,
                ),
                bottomNavigationBar: full
                    ? null
                    : _BottomBar(
                        hide: _hide,
                        resume: !onReels,
                        tabs: visible,
                        selectedIndex: selected,
                        onSelected: goVisible,
                      ),
              );
            },
          );
        }
        final extended = width >= KBreakpoints.expanded;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                // the rail stays on screen inside a subject: its colour
                ValueListenableBuilder(
                  valueListenable: NavSubject.current,
                  builder: (context, subject, _) {
                    // Play: the amber pill (brief A)
                    final play =
                        selected >= 0 && visible[selected] == AppTab.play;
                    return NavigationRail(
                    indicatorColor: play
                        ? playAmber
                        : subject == null
                        ? null
                        : context.fc.subjectTint(subject),
                    selectedIconTheme: play
                        ? const IconThemeData(color: onPlayAmber)
                        : subject == null
                        ? null
                        : IconThemeData(color: context.fc.subject(subject)),
                    extended: extended,
                    selectedIndex: selected < 0 ? null : selected,
                    onDestinationSelected: (i) {
                      if (i != selected) {
                        Haptics.selection();
                      }
                      goVisible(i);
                    },
                    labelType: extended
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    destinations: [
                      for (final t in tabs)
                        NavigationRailDestination(
                          icon: Icon(t.icon),
                          selectedIcon: Icon(t.selectedIcon),
                          label: Text(t.label),
                        ),
                    ],
                  );
                  },
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: context.kc.border,
                ),
                Expanded(
                  child: Column(
                    children: [
                      const StorageWarningBanner(
                        margin: EdgeInsets.all(KSpace.sm),
                      ),
                      const UpdateAvailableBanner(
                        margin: EdgeInsets.all(KSpace.sm),
                      ),
                      Expanded(child: _shell),
                      // the resume bar on tab roots only
                      ValueListenableBuilder<int>(
                        valueListenable: depth,
                        builder: (context, _, _) =>
                            onReels ||
                                widget.observers.fullScreen(
                                  _shell.currentIndex,
                                )
                            ? const SizedBox.shrink()
                            : const Padding(
                                padding: EdgeInsets.only(top: KSpace.sm),
                                // centred, never stretched across a laptop
                                child: MaxWidthBox(
                                  child: FhemtFrame(child: ResumeBar()),
                                ),
                              ),
                      ),
                    ],
                  ),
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

/// The banners (storage, update) above the Fhemt pill (offline: one strip
/// for the whole app, OfflineFrame).
class _BottomBar extends ConsumerWidget {
  const _BottomBar({
    required this.hide,
    this.resume = true,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
  });

  final NavHideController hide;

  /// false on the Reels tab (the cards are already on screen).
  final bool resume;
  final List<AppTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // tonight's real Night Battle: lobby open or live -> red dot on Home
    final live = ref.watch(homeLiveSignalProvider);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: KSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              StorageWarningBanner(margin: EdgeInsets.only(bottom: KSpace.sm)),
              UpdateAvailableBanner(margin: EdgeInsets.only(bottom: KSpace.sm)),
            ],
          ),
        ),
        FhemtFrame(
          child: ValueListenableBuilder<bool>(
            valueListenable: hide,
            builder: (context, hidden, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // «Continue …» above the pill; leaves with it on scroll
                if (resume)
                  IgnorePointer(
                    ignoring: hidden,
                    child: AnimatedOpacity(
                      opacity: hidden ? 0 : 1,
                      duration: KMotion.normal,
                      child: const ResumeBar(),
                    ),
                  ),
                ValueListenableBuilder(
                  valueListenable: NavSubject.current,
                  builder: (context, subject, _) => FhemtNavBar(
                    tabs: tabs,
                    selectedIndex: selectedIndex,
                    onSelected: onSelected,
                    hidden: hidden,
                    live: live,
                    subject: subject,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
