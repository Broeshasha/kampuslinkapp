import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../data/games/game_progress.dart';
import '../../../data/games/world_builder.dart';
import '../../../render/math_text.dart';
import '../core/core_loop.dart' show contentDirection;
import '../games_strings.dart';
import '../look.dart';
import '../motion.dart';
import '../tokens.dart';
import 'robot.dart';

/// One world as the map shows it.
class MapWorld {
  const MapWorld({required this.world, required this.unlocked, required this.records});

  final World world;
  final bool unlocked;
  final Map<int, LevelRecord> records;

  int get stars => records.values.fold(0, (a, r) => a + r.stars);

  /// The highest level with a star (0 = none yet).
  int get reached => records.entries
      .where((e) => e.value.stars > 0)
      .fold(0, (a, e) => e.key > a ? e.key : a);

  /// Founder (5 Dec): every level already unlocked can be replayed at any
  /// time. Open = level 1, any level up to one after the highest starred
  /// level (a star from a lesson's game on level 5 opens 1-6), or a level
  /// already played. Stars never drop, so a level never locks again.
  bool levelOpen(int n) {
    if (!unlocked) return false;
    if (n <= reached + 1) return true;
    final r = records[n];
    return r != null && (r.stars > 0 || r.plays > 0);
  }
}

/// Where the glow + avatar + Play button go: the level after the highest
/// starred one of the first open world that is not finished (worlds in
/// order); else the last level of the last open world. Older levels stay
/// open for practice but do not pull the Play button back.
({int world, int level})? currentLevel(List<MapWorld> worlds) {
  for (var w = 0; w < worlds.length; w++) {
    if (!worlds[w].unlocked) continue;
    final next = worlds[w].reached + 1;
    if (next <= worlds[w].world.levels.length) return (world: w, level: next);
  }
  final open = [
    for (var w = 0; w < worlds.length; w++)
      if (worlds[w].unlocked) w,
  ];
  if (open.isEmpty) return null;
  return (world: open.last, level: worlds[open.last].world.levels.length);
}

IconData modeIcon(LevelMode m) => switch (m) {
  LevelMode.warmUp => Icons.wb_sunny_rounded,
  LevelMode.speedTf => Icons.flash_on_rounded,
  LevelMode.classic => Icons.calculate_rounded,
  LevelMode.findMistake => Icons.search_rounded,
  LevelMode.survival => Icons.favorite_rounded,
  LevelMode.breather => Icons.spa_rounded,
  LevelMode.timeAttack => Icons.timer_rounded,
  LevelMode.boss => Icons.workspace_premium_rounded,
};

/// The world map of one subject (GAMES_BRIEF B): a vertical path going up,
/// level buttons with stars, the current level glowing with the avatar and
/// a big Play button, a banner per world, locked worlds faded with one line.
/// Works offline: everything comes from the phone.
class WorldMapView extends StatefulWidget {
  const WorldMapView({
    super.key,
    required this.subject,
    required this.worlds,
    required this.onPlay,
    this.modesOn = true,
    this.header,
  });

  final FSubject subject;
  final List<MapWorld> worlds;
  final void Function(int world, int level) onPlay;

  /// Switch p2_game_modes: off = levels show the classic icon.
  final bool modesOn;
  final Widget? header;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView> {
  final _currentKey = GlobalKey();
  final _stackKey = GlobalKey();
  ScrollController? _scroll;
  List<GlobalKey> _sections = [], _banners = [];

  /// The world under the top of the screen, and whether its banner is out
  /// of view (then a slim pinned title says which world this is).
  int? _shown;
  bool _pinned = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _toCurrent(6));
  }

  /// Puts the current level in the middle. The list is lazy: when the
  /// opening guess missed it (long titles), step towards its world.
  void _toCurrent(int tries) {
    if (!mounted) return;
    final c = _currentKey.currentContext;
    final cur = currentLevel(widget.worlds);
    final sc = _scroll;
    if (c != null) {
      Scrollable.ensureVisible(c, alignment: 0.5, duration: Duration.zero);
    } else if (cur != null && sc != null && sc.hasClients && tries > 0) {
      final built = [
        for (var w = 0; w < _sections.length; w++)
          if (_sections[w].currentContext != null) w,
      ];
      final pos = sc.position;
      final step = pos.viewportDimension * 0.8;
      final below = built.isEmpty || built.last < cur.world;
      final target = (pos.pixels + (below ? step : -step)).clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if (target != pos.pixels) {
        sc.jumpTo(target);
        WidgetsBinding.instance.addPostFrameCallback((_) => _toCurrent(tries - 1));
        return;
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _where());
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  /// A banner is about this tall (its exact height depends on the title):
  /// only used to open the list near the current level before
  /// ensureVisible puts it in the middle.
  static const _bannerGuess = 112.0;

  static double _rowH(LevelSpec l) => l.isBoss ? _WorldSection.bossRowH : _WorldSection.rowH;

  /// Scroll offset (from the bottom: the list is reversed) that puts the
  /// current level near the middle of a [viewport] high screen.
  double _openingOffset(({int world, int level})? current, double viewport) {
    if (current == null || !viewport.isFinite) return 0;
    var off = KSpace.xl;
    for (var w = 0; w < current.world; w++) {
      off += _bannerGuess + KSpace.md;
      for (final l in widget.worlds[w].world.levels) {
        off += _rowH(l);
      }
    }
    final levels = widget.worlds[current.world].world.levels;
    for (var k = 1; k < current.level && k <= levels.length; k++) {
      off += _rowH(levels[k - 1]);
    }
    if (current.level <= levels.length) {
      final l = levels[current.level - 1];
      off += _rowH(l) - (l.isBoss ? 42 : 32);
    }
    return math.max(0, off - viewport / 2);
  }

  Rect? _rect(GlobalKey k, RenderBox stack) {
    final box = k.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final o = box.localToGlobal(Offset.zero, ancestor: stack);
    return o & box.size;
  }

  void _where() {
    if (!mounted) return;
    final stack = _stackKey.currentContext?.findRenderObject();
    if (stack is! RenderBox || !stack.hasSize) return;
    const probe = 72.0;
    int? shown;
    for (var w = 0; w < _sections.length; w++) {
      final r = _rect(_sections[w], stack);
      if (r != null && r.top <= probe && r.bottom > probe) shown = w;
    }
    var pinned = false;
    if (shown != null) {
      final b = _rect(_banners[shown], stack);
      pinned = b == null || b.bottom < KSpace.sm;
    }
    if (shown != _shown || pinned != _pinned) {
      setState(() {
        _shown = shown;
        _pinned = pinned;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = currentLevel(widget.worlds);
    final n = widget.worlds.length;
    if (_sections.length != n) {
      _sections = [for (var i = 0; i < n; i++) GlobalKey()];
      _banners = [for (var i = 0; i < n; i++) GlobalKey()];
    }
    final shown = _shown;
    final header = widget.header;
    // the first world at the bottom: the path goes up. Lazy (low-end
    // phones: 10 worlds at once = ~830 ms first frame on a PC): only the
    // worlds on screen are built, and the list opens right at the current
    // level (estimated offset, then exact with ensureVisible).
    return Stack(
      key: _stackKey,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final controller = _scroll ??= ScrollController(
              initialScrollOffset: _openingOffset(current, box.maxHeight),
            );
            return NotificationListener<ScrollNotification>(
              onNotification: (_) {
                _where();
                return false;
              },
              child: ListView.builder(
                controller: controller,
                reverse: true,
                padding: const EdgeInsets.only(bottom: KSpace.xl, top: KSpace.md),
                itemCount: n + (header == null ? 0 : 1),
                itemBuilder: (context, w) => w >= n
                    ? header!
                    : KeyedSubtree(
                        key: _sections[w],
                        child: _WorldSection(
                          index: w,
                          data: widget.worlds[w],
                          subject: widget.subject,
                          modesOn: widget.modesOn,
                          current: current?.world == w ? current!.level : null,
                          currentKey: _currentKey,
                          bannerKey: _banners[w],
                          onPlay: (lv) => widget.onPlay(w, lv),
                        ),
                      ),
              ),
            );
          },
        ),
        if (_pinned && shown != null && shown < n)
          PositionedDirectional(
            top: KSpace.sm,
            start: KSpace.lg,
            end: KSpace.lg,
            child: WorldTitleBar(
              data: widget.worlds[shown],
              accent: context.fc.chapter(widget.subject, widget.worlds[shown].world.number - 1),
            ),
          ),
      ],
    );
  }
}

/// The slim pinned "World N · title" bar (the banner of the world in view
/// is scrolled away: at the default scroll the map shows the current
/// level, far below its banner).
class WorldTitleBar extends StatelessWidget {
  const WorldTitleBar({super.key, required this.data, required this.accent});

  final MapWorld data;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final g = GamesStrings.of(context);
    final fc = context.fc;
    final w = data.world;
    // calm (games polish 9 Dec): a light pill with a soft shadow, the
    // world's colour only on its name (strong colour = main button only)
    final style = FType.label.copyWith(color: fc.text, fontWeight: FontWeight.w700);
    return IgnorePointer(
      child: DecoratedBox(
        key: const ValueKey('world-title-bar'),
        decoration: BoxDecoration(
          color: fc.surfaceRaised,
          borderRadius: BorderRadius.circular(FRadius.pill),
          boxShadow: FhemtLook.of(context).lite ? null : FElev.float(fc),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.md, vertical: KSpace.sm),
          child: Row(
            children: [
              Text(g.world(w.number), maxLines: 1, style: style.copyWith(color: fc.readable(accent))),
              if (w.title.isNotEmpty) ...[
                Text(' · ', style: style),
                Flexible(
                  child: MathText(
                    w.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: contentDirection(w.title),
                    style: style,
                  ),
                ),
              ],
              const Spacer(),
              Icon(Icons.star_rounded, size: 16, color: fc.xp),
              Text(' ${data.stars}', style: style),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorldSection extends StatelessWidget {
  const _WorldSection({
    required this.index,
    required this.data,
    required this.subject,
    required this.modesOn,
    required this.current,
    required this.currentKey,
    required this.bannerKey,
    required this.onPlay,
  });

  final GlobalKey bannerKey;
  final int index;
  final MapWorld data;
  final FSubject subject;
  final bool modesOn;
  final int? current;
  final GlobalKey currentKey;
  final ValueChanged<int> onPlay;

  static const rowH = 112.0, bossRowH = 150.0;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final accent = fc.chapter(subject, data.world.number - 1);
    final levels = data.world.levels;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Opacity(
      opacity: data.unlocked ? 1 : 0.5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _WorldBanner(key: bannerKey, data: data, subject: subject, accent: accent),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final amp = math.min(width * 0.24, 120.0);
              // rows top -> bottom: level 10 (boss) first, level 1 last
              final tops = <int, double>{};
              var y = KSpace.md;
              for (var n = levels.length; n >= 1; n--) {
                tops[n] = y;
                y += levels[n - 1].isBoss ? bossRowH : rowH;
              }
              final height = y;
              double colW(LevelSpec l) => l.isBoss ? 168 : 112;
              double left(LevelSpec l) {
                final i = l.number - 1;
                final dx = amp * math.sin(i * 1.15) * (rtl ? -1 : 1);
                final w = colW(l);
                return (width / 2 + dx - w / 2).clamp(KSpace.sm, math.max(KSpace.sm, width - w - KSpace.sm));
              }

              Offset center(LevelSpec l) =>
                  Offset(left(l) + colW(l) / 2, tops[l.number]! + (l.isBoss ? 42 : 32));
              final centers = [for (final l in levels) center(l)];
              return SizedBox(
                height: height,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _PathPainter(
                          points: centers,
                          done: [for (final l in levels) (data.records[l.number]?.stars ?? 0) > 0],
                          color: accent,
                          idle: fc.hairline,
                        ),
                      ),
                    ),
                    for (final l in levels)
                      Positioned(
                        left: left(l),
                        top: tops[l.number],
                        width: colW(l),
                        child: _LevelNode(
                          key: current == l.number ? currentKey : null,
                          spec: l,
                          record: data.records[l.number] ?? const LevelRecord(),
                          open: data.levelOpen(l.number),
                          current: current == l.number,
                          accent: accent,
                          mode: modesOn || l.mode.classicRules ? l.mode : LevelMode.classic,
                          onTap: () => data.levelOpen(l.number)
                              ? onPlay(l.number)
                              : ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                                  SnackBar(content: Text(data.unlocked ? g.levelLockedWhy : g.lockedWhy)),
                                ),
                        ),
                      ),
                    if (current != null)
                      _PlayButton(
                        center: centers[current! - 1],
                        width: width,
                        accent: accent,
                        onTap: () => onPlay(current!),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PathPainter extends CustomPainter {
  _PathPainter({required this.points, required this.done, required this.color, required this.idle});

  final List<Offset> points;
  final List<bool> done;
  final Color color, idle;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i], b = points[i + 1];
      final p = Paint()
        ..color = done[i] ? color.withValues(alpha: 0.7) : idle
        ..strokeWidth = 8
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..quadraticBezierTo(a.dx, mid.dy, mid.dx, mid.dy)
        ..quadraticBezierTo(b.dx, mid.dy, b.dx, b.dy);
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.points != points || old.color != color || old.done != done;
}

class _LevelNode extends StatelessWidget {
  const _LevelNode({
    super.key,
    required this.spec,
    required this.record,
    required this.open,
    required this.current,
    required this.accent,
    required this.mode,
    required this.onTap,
  });

  final LevelSpec spec;
  final LevelRecord record;
  final bool open, current;
  final Color accent;
  final LevelMode mode;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final g = GamesStrings.of(context);
    final look = FhemtLook.of(context);
    final boss = spec.isBoss;
    final size = boss ? 84.0 : 64.0;
    final fill = !open
        ? fc.surfaceSunken
        : record.stars > 0
        ? accent
        : fc.surface;
    final onFill = record.stars > 0 && open ? FhemtColors.onColor(accent) : fc.text;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: '${g.level(spec.number)}, ${g.mode(mode)}, ${g.starsOf(record.stars, 3)}',
          excludeSemantics: true,
          child: SizedBox(
            width: size + 16,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Material(
                  color: fill,
                  shape: CircleBorder(
                    side: BorderSide(color: open ? accent : fc.hairline, width: current ? 4 : 2),
                  ),
                  elevation: current && look.glow ? 6 : 0,
                  shadowColor: accent,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onTap,
                    child: SizedBox(
                      width: size,
                      height: size,
                      child: Center(
                        child: !open
                            ? Icon(Icons.lock_rounded, color: fc.textFaint)
                            : boss
                            ? Icon(Icons.workspace_premium_rounded, size: 40, color: record.stars > 0 ? onFill : fc.xp)
                            : Text('${spec.number}', style: FType.number(22, color: onFill)),
                      ),
                    ),
                  ),
                ),
                if (current && look.glow)
                  IgnorePointer(
                    child: Container(
                      width: size + 14,
                      height: size + 14,
                      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: FElev.glow(accent)),
                    ),
                  ),
                // mode icon: only on levels that are open (fewer badges)
                if (open)
                  PositionedDirectional(
                    top: -4,
                    end: 0,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: fc.surfaceRaised,
                        shape: BoxShape.circle,
                        boxShadow: look.lite ? null : FElev.float(fc),
                      ),
                      child: Icon(modeIcon(mode), size: 14, color: fc.readable(accent)),
                    ),
                  ),
                if (current)
                  PositionedDirectional(
                    bottom: -6,
                    start: -4,
                    child: StudentAvatar(size: 30, color: accent),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        _Stars(n: record.stars, color: fc.xp, idle: fc.hairline),
        if (boss) ...[
          const SizedBox(height: 4),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: fc.tint(fc.xp, 0.25),
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                g.realBac,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: FType.caption.copyWith(color: fc.readable(fc.xp), fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.n, required this.color, required this.idle});

  final int n;
  final Color color, idle;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++)
        Icon(i < n ? Icons.star_rounded : Icons.star_outline_rounded, size: 18, color: i < n ? color : idle),
    ],
  );
}

/// The big Play button next to the current level (on the side with room).
class _PlayButton extends StatelessWidget {
  const _PlayButton({required this.center, required this.width, required this.accent, required this.onTap});

  final Offset center;
  final double width;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = GamesStrings.of(context);
    final onLeft = center.dx > width / 2;
    // the page margin on the screen side (screenshot review 360x800: the
    // pill touched the edge)
    const margin = KSpace.lg;
    final room = (onLeft ? center.dx - 56 : width - center.dx - 56) - margin;
    final w = room.clamp(88.0, 150.0);
    final x = onLeft
        ? (center.dx - 52 - w).clamp(margin, math.max(margin, width - w - margin).toDouble())
        : (center.dx + 52).clamp(margin, math.max(margin, width - w - margin).toDouble());
    return Positioned(
      left: x,
      top: center.dy - 26,
      width: w,
      height: 52,
      child: Pressable(
        child: FilledButton.icon(
        key: const ValueKey('map-play'),
        style: FilledButton.styleFrom(
          backgroundColor: FhemtColors.mainFill(accent),
          foregroundColor: FhemtColors.onMain,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FRadius.pill)),
        ),
        onPressed: onTap,
        icon: const Icon(Icons.play_arrow_rounded, size: 26),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(g.play, maxLines: 1, style: FType.headline),
        ),
        ),
      ),
    );
  }
}

/// World banner: chapter name, subject colour, an original drawn emblem
/// (subject icon on an eight-point star, a shape of Algerian tiles), stars.
class _WorldBanner extends StatelessWidget {
  const _WorldBanner({super.key, required this.data, required this.subject, required this.accent});

  final MapWorld data;
  final FSubject subject;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final g = GamesStrings.of(context);
    final w = data.world;
    final on = FhemtColors.onColor(accent);
    return Container(
      margin: const EdgeInsets.fromLTRB(KSpace.lg, KSpace.lg, KSpace.lg, 0),
      padding: const EdgeInsets.all(KSpace.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KRadius.card),
        // lite: flat. Else a soft shade that moves AWAY from the text
        // colour, so the text keeps its contrast across the whole banner.
        color: accent,
        gradient: FhemtLook.of(context).lite
            ? null
            : LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [accent, Color.lerp(accent, on == FPalette.white ? FPalette.shade : FPalette.white, 0.14)!],
              ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: CustomPaint(
              painter: _StarTile(color: on.withValues(alpha: 0.25)),
              child: Icon(data.unlocked ? subject.icon : Icons.lock_rounded, color: on, size: 28),
            ),
          ),
          const SizedBox(width: KSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.world(w.number), style: FType.label.copyWith(color: on.withValues(alpha: 0.85))),
                if (w.title.isNotEmpty)
                  MathText(
                    w.title,
                    textDirection: contentDirection(w.title),
                    style: FType.headline.copyWith(color: on),
                  ),
                const SizedBox(height: 2),
                if (data.unlocked)
                  Row(
                    children: [
                      Icon(Icons.star_rounded, size: 16, color: on),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          g.starsOf(data.stars, w.levels.length * 3),
                          style: FType.caption.copyWith(color: on),
                        ),
                      ),
                    ],
                  )
                else
                  Text(g.lockedWhy, style: FType.caption.copyWith(color: on)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Eight-point star (two squares), drawn: an original simple motif.
class _StarTile extends CustomPainter {
  _StarTile({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide * 0.36;
    final p = Paint()..color = color;
    canvas.drawRect(Rect.fromCenter(center: c, width: r * 2, height: r * 2), p);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(math.pi / 4);
    canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 2), p);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StarTile old) => old.color != color;
}
