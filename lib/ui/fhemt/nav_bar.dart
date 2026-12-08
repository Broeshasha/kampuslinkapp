import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart' show HapticFeedback;

import '../../app/shell_tabs.dart';
import '../../core/theme/tokens.dart';
import 'fhemt_strings.dart';
import 'look.dart';
import 'tokens.dart';

/// What the Home icon shows (only from the REAL Live schedule).
enum LiveSignalKind { none, countdown, live, night }

@immutable
class LiveSignalState {
  const LiveSignalState.none() : kind = LiveSignalKind.none, minutesLeft = 0;
  const LiveSignalState.countdown(this.minutesLeft)
    : kind = LiveSignalKind.countdown;
  const LiveSignalState.live() : kind = LiveSignalKind.live, minutesLeft = 0;
  const LiveSignalState.night() : kind = LiveSignalKind.night, minutesLeft = 0;

  final LiveSignalKind kind;

  /// 0-30, only for [LiveSignalKind.countdown].
  final int minutesLeft;

  /// From the next real game start (null = none). Ring for the 30 minutes
  /// before; live while [liveUntil] is ahead.
  factory LiveSignalState.fromSchedule({
    required DateTime now,
    DateTime? nextStart,
    DateTime? liveUntil,
    bool nightWindow = false,
  }) {
    if (liveUntil != null &&
        now.isBefore(liveUntil) &&
        (nextStart == null || !now.isBefore(nextStart))) {
      return const LiveSignalState.live();
    }
    if (nextStart != null) {
      final m = nextStart.difference(now).inSeconds / 60;
      if (m > 0 && m <= 30) return LiveSignalState.countdown(m.ceil());
    }
    if (nightWindow) return const LiveSignalState.night();
    return const LiveSignalState.none();
  }
}

/// Hides the nav pill on scroll down, shows it on scroll up / at the top.
class NavHideController extends ValueNotifier<bool> {
  NavHideController() : super(false);

  bool get hidden => value;

  bool handle(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is UserScrollNotification) {
      if (n.direction == ScrollDirection.reverse && n.metrics.pixels > 80) {
        value = true;
      } else if (n.direction == ScrollDirection.forward) {
        value = false;
      }
    } else if (n is ScrollUpdateNotification && n.metrics.pixels <= 0) {
      value = false;
    }
    return false;
  }

  void show() => value = false;
}

/// The subject the student is inside (module, Play map, game), or null.
/// Pages wrap themselves in [NavSubjectScope]; the nav pill and the rail
/// tint their active item with it (brand colour when null).
abstract final class NavSubject {
  static final ValueNotifier<FSubject?> current = ValueNotifier(null);
  static final List<FSubject> _stack = [];

  static void _sync() {
    void set() => current.value = _stack.isEmpty ? null : _stack.last;
    // pages come and go while the tree builds: publish after the frame
    final b = SchedulerBinding.instance;
    if (b.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      b.addPostFrameCallback((_) => set());
      b.ensureVisualUpdate();
    } else {
      set();
    }
  }
}

/// Marks [child] as "inside [subject]" while it is on screen (general =
/// not a subject: nothing changes).
class NavSubjectScope extends StatefulWidget {
  const NavSubjectScope({
    super.key,
    required this.subject,
    required this.child,
  });

  final FSubject subject;
  final Widget child;

  @override
  State<NavSubjectScope> createState() => _NavSubjectScopeState();
}

class _NavSubjectScopeState extends State<NavSubjectScope> {
  FSubject? _pushed;

  void _push() {
    if (widget.subject == FSubject.general) return;
    _pushed = widget.subject;
    NavSubject._stack.add(widget.subject);
    NavSubject._sync();
  }

  void _pop() {
    final p = _pushed;
    if (p == null) return;
    NavSubject._stack.remove(p);
    _pushed = null;
    NavSubject._sync();
  }

  @override
  void initState() {
    super.initState();
    _push();
  }

  @override
  void didUpdateWidget(NavSubjectScope old) {
    super.didUpdateWidget(old);
    if (old.subject != widget.subject) {
      _pop();
      _push();
    }
  }

  @override
  void dispose() {
    _pop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

@immutable
class FhemtTab {
  const FhemtTab(this.icon, this.selectedIcon, this.label, {this.id});
  final IconData icon, selectedIcon;
  final String label;

  /// Which tab (null in old callers that only draw icons).
  final AppTab? id;

  /// Play is the highlighted tab (amber pill when active, brief A).
  bool get highlighted => id == AppTab.play;
}

/// The Play pill colour (founder brief 8 Dec: amber #FFB703).
const playAmber = Color(0xFFFFB703);

/// Dark text / icon on the amber pill (AA: about 10:1).
const onPlayAmber = Color(0xFF1B1300);

FhemtTab fhemtTab(FhemtStrings s, AppTab t) => switch (t) {
  AppTab.home => FhemtTab(
    Icons.home_outlined,
    Icons.home_rounded,
    s.tabHome,
    id: t,
  ),
  AppTab.study => FhemtTab(
    Icons.menu_book_outlined,
    Icons.menu_book_rounded,
    s.tabStudy,
    id: t,
  ),
  AppTab.play => FhemtTab(
    Icons.sports_esports_outlined,
    Icons.sports_esports_rounded,
    s.tabPlay,
    id: t,
  ),
  AppTab.reels => FhemtTab(
    Icons.video_library_outlined,
    Icons.video_library_rounded,
    s.tabReels,
    id: t,
  ),
  AppTab.me => FhemtTab(
    Icons.account_circle_outlined,
    Icons.account_circle_rounded,
    s.tabMe,
    id: t,
  ),
};

/// The nav items in [tabs] order (default Home · Study · Play · Me).
List<FhemtTab> fhemtTabs(
  FhemtStrings s, [
  List<AppTab> tabs = defaultShellTabs,
]) => [for (final t in tabs) fhemtTab(s, t)];

/// Floating tab pill (DESIGN_SPEC 5; tabs from the server, brief A): 60 high, icons only, the active
/// tab named inside a capsule in [accent]. Glass, or solid in lite mode.
class FhemtNavBar extends StatelessWidget {
  const FhemtNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.tabs = defaultShellTabs,
    this.accent,
    this.subject,
    this.live = const LiveSignalState.none(),
    this.hidden = false,
  });

  static const double height = 60;

  /// The tabs shown, in order; [selectedIndex] / [onSelected] are positions
  /// in this list (-1 = none selected).
  final List<AppTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Subject colour in Study / lessons; brand elsewhere (null).
  final Color? accent;

  /// Inside a subject: its colour (AA tones, wins over [accent]).
  final FSubject? subject;
  final LiveSignalState live;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final s = FhemtStrings.of(context);
    final tabs = fhemtTabs(s, this.tabs);
    final sub = subject == FSubject.general ? null : subject;
    final a = sub != null ? fc.subject(sub) : (accent ?? fc.brand);
    // active item: text/icon colour and its capsule fill
    final fg = sub != null ? fc.subject(sub) : fc.readable(a);
    final fill = sub != null ? fc.subjectTint(sub) : fc.tint(a, 0.22);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return AnimatedSlide(
      offset: hidden ? const Offset(0, 1.6) : Offset.zero,
      duration: look.d(FMotion.navHide),
      curve: hidden ? FMotion.curveOut : FMotion.curveIn,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KSpace.lg,
          0,
          KSpace.lg,
          KSpace.md + bottom,
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: GlassSurface(
              radius: FRadius.pill,
              child: SizedBox(
                height: height,
                child: Row(
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      Expanded(
                        flex: i == selectedIndex ? 2 : 1,
                        child: _NavItem(
                          tab: tabs[i],
                          index: i,
                          count: tabs.length,
                          selected: i == selectedIndex,
                          accent: a,
                          fg: fg,
                          fill: fill,
                          live: tabs[i].id == AppTab.home
                              ? live
                              : const LiveSignalState.none(),
                          onTap: () {
                            if (i != selectedIndex) {
                              HapticFeedback.selectionClick();
                            }
                            onSelected(i);
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.tab,
    required this.index,
    required this.count,
    required this.selected,
    required this.accent,
    required this.fg,
    required this.fill,
    required this.live,
    required this.onTap,
  });

  final FhemtTab tab;
  final int index, count;
  final bool selected;
  final Color accent, fg, fill;
  final LiveSignalState live;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final look = FhemtLook.of(context);
    final s = FhemtStrings.of(context);
    // Play: amber pill when active, an amber icon when not (brief A)
    final amber = tab.highlighted;
    final fg = selected
        ? (amber ? onPlayAmber : this.fg)
        : (amber ? fc.readable(playAmber) : fc.textSoft);
    final fill = amber ? playAmber : this.fill;
    final liveText = switch (live.kind) {
      LiveSignalKind.live => ', ${s.liveNow}',
      LiveSignalKind.countdown => ', ${s.liveIn(live.minutesLeft)}',
      LiveSignalKind.night => ', ${s.nightBattle}',
      LiveSignalKind.none => '',
    };
    final icon = LiveSignal(
      state: live,
      child: Icon(selected ? tab.selectedIcon : tab.icon, color: fg, size: 24),
    );
    return Semantics(
      selected: selected,
      button: true,
      label: '${tab.label}$liveText',
      hint: '${index + 1}/$count',
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 32,
        child: Center(
          child: AnimatedContainer(
            duration: look.d(FMotion.normal),
            curve: FMotion.curveIn,
            padding: EdgeInsets.symmetric(
              horizontal: selected ? KSpace.md : KSpace.sm,
              vertical: KSpace.sm,
            ),
            decoration: BoxDecoration(
              color: selected ? fill : Colors.transparent,
              borderRadius: BorderRadius.circular(FRadius.pill),
              boxShadow: selected && look.glow
                  ? FElev.glow(amber ? playAmber : accent)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                icon,
                if (selected) ...[
                  const SizedBox(width: KSpace.xs + 2),
                  Flexible(
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      overflow: TextOverflow.fade,
                      softWrap: false,
                      style: FType.label.copyWith(color: fg),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The Live signal around an icon: emptying ring, pulsing red dot or moon.
class LiveSignal extends StatefulWidget {
  const LiveSignal({super.key, required this.state, required this.child});

  final LiveSignalState state;
  final Widget child;

  @override
  State<LiveSignal> createState() => _LiveSignalState();
}

class _LiveSignalState extends State<LiveSignal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: FMotion.pulse,
  );

  void _sync() {
    final look = FhemtLook.of(context);
    // still dot in lite mode and with reduce motion
    final want =
        widget.state.kind == LiveSignalKind.live &&
        look.animate &&
        !look.lite &&
        TickerMode.valuesOf(context).enabled;
    if (want && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!want && _pulse.isAnimating) {
      _pulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LiveSignal old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final st = widget.state;
    return RepaintBoundary(
      child: SizedBox(
        width: 30,
        height: 30,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (st.kind == LiveSignalKind.countdown)
              CustomPaint(
                size: const Size(30, 30),
                painter: _RingPainter(
                  fraction: (st.minutesLeft / 30).clamp(0.0, 1.0),
                  color: fc.live,
                  track: fc.hairline,
                ),
              ),
            widget.child,
            if (st.kind == LiveSignalKind.live)
              PositionedDirectional(
                top: 0,
                end: 0,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, _) {
                    final t = _pulse.value;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 9 + 8 * t,
                          height: 9 + 8 * t,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: fc.live.withValues(alpha: 0.35 * (1 - t)),
                          ),
                        ),
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: fc.live,
                            border: Border.all(color: fc.surface, width: 1.5),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            if (st.kind == LiveSignalKind.night)
              PositionedDirectional(
                top: -2,
                end: -2,
                child: Icon(Icons.nightlight_round, size: 13, color: fc.night),
              ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  final double fraction;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(1.5);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    canvas.drawArc(
      r,
      -math.pi / 2,
      math.pi * 2 * fraction,
      false,
      p..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}
