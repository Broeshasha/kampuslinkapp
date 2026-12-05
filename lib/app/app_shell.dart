import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../features/daily5/fhemt_frame.dart';
import '../ui/fhemt/fhemt_strings.dart';
import '../ui/fhemt/nav_bar.dart';
import '../ui/fhemt/tokens.dart' show FhemtThemeX;
import '../ui/offline_banner.dart';
import '../ui/storage_banner.dart';
import 'home_live_signal.dart';

/// Tab order of the shell (router branches in the same order).
abstract final class ShellTab {
  static const home = 0;
  static const study = 1;
  static const reels = 2;
  static const me = 3;
  static const count = 4;
}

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
  final tabs = List.generate(ShellTab.count, (_) => TabDepthObserver());

  /// true = the current tab shows a page above its root: no nav bar.
  bool fullScreen(int tab) => tabs[tab].depth.value > 1;
}

/// The 4-tab frame (Phase 2): Home / Study / Reels / Me.
/// compact (<600): the floating Fhemt pill (icons, the active tab named).
/// medium: rail with labels. expanded (>=840): extended rail.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.navigationShell,
    required this.observers,
  });

  final StatefulNavigationShell navigationShell;
  final ShellObservers observers;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _hide = NavHideController();

  StatefulNavigationShell get _shell => widget.navigationShell;

  @override
  void dispose() {
    _hide.dispose();
    super.dispose();
  }

  void _go(int index) {
    _hide.show();
    _shell.goBranch(index, initialLocation: index == _shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final s = FhemtStrings.of(context);
    final tabs = fhemtTabs(s);
    final depth = widget.observers.tabs[_shell.currentIndex].depth;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width < KBreakpoints.medium) {
          return ValueListenableBuilder<int>(
            valueListenable: depth,
            builder: (context, _, _) {
              final full = widget.observers.fullScreen(_shell.currentIndex);
              final index = _shell.currentIndex;
              return Scaffold(
                // Home runs behind the floating pill (as before).
                extendBody: !full && index == ShellTab.home,
                body: NotificationListener<ScrollNotification>(
                  // Home: the pill hides on scroll down, back on scroll up
                  // (other tabs keep it: they do not run behind it)
                  onNotification: (n) =>
                      index == ShellTab.home ? _hide.handle(n) : false,
                  child: _shell,
                ),
                bottomNavigationBar: full
                    ? null
                    : _BottomBar(
                        hide: _hide,
                        selectedIndex: index,
                        onSelected: _go,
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
                  builder: (context, subject, _) => NavigationRail(
                    indicatorColor: subject == null
                        ? null
                        : context.fc.subjectTint(subject),
                    selectedIconTheme: subject == null
                        ? null
                        : IconThemeData(color: context.fc.subject(subject)),
                    extended: extended,
                    selectedIndex: _shell.currentIndex,
                    onDestinationSelected: (i) {
                      if (i != _shell.currentIndex) {
                        HapticFeedback.selectionClick();
                      }
                      _go(i);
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
                  ),
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: context.kc.border,
                ),
                Expanded(
                  child: Column(
                    children: [
                      const OfflineBanner(margin: EdgeInsets.all(KSpace.sm)),
                      const StorageWarningBanner(
                        margin: EdgeInsets.all(KSpace.sm),
                      ),
                      const UpdateAvailableBanner(
                        margin: EdgeInsets.all(KSpace.sm),
                      ),
                      Expanded(child: _shell),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The banners (offline, storage, update) above the Fhemt pill.
class _BottomBar extends ConsumerWidget {
  const _BottomBar({
    required this.hide,
    required this.selectedIndex,
    required this.onSelected,
  });

  final NavHideController hide;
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
              OfflineBanner(margin: EdgeInsets.only(bottom: KSpace.sm)),
              StorageWarningBanner(margin: EdgeInsets.only(bottom: KSpace.sm)),
              UpdateAvailableBanner(margin: EdgeInsets.only(bottom: KSpace.sm)),
            ],
          ),
        ),
        FhemtFrame(
          child: ValueListenableBuilder<bool>(
            valueListenable: hide,
            builder: (context, hidden, _) => ValueListenableBuilder(
              valueListenable: NavSubject.current,
              builder: (context, subject, _) => FhemtNavBar(
                selectedIndex: selectedIndex,
                onSelected: onSelected,
                hidden: hidden,
                live: live,
                subject: subject,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
