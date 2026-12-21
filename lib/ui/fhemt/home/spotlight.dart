import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../data/content/content_source.dart' show cdnBaseUrl;
import '../fhemt_strings.dart';
import '../games_strings.dart';
import '../look.dart';
import '../models.dart';
import '../streak.dart';
import '../tokens.dart';
import 'spot_image_cache.dart';

/// Slide types home.json may send in "spotlight" (others are skipped).
enum SpotType {
  live,
  challenge,
  bacCountdown,
  newContent,
  room,
  personal,
  welcomeBack,
  calendar,
  videoSeries,
  firstMatch,
  joinChannels,
  // game slides (made by the app, founder 4 Dec)
  playBot,
  newWorld,
  nightBattle,
  bacNight,
  challengeFriend,
}

/// A game that starts at [SpotSlide.startsAt]: shown before it starts,
/// first from 60 min before, with a live countdown.
bool isTimedSpot(SpotType t) =>
    t == SpotType.live || t == SpotType.nightBattle || t == SpotType.bacNight;

SpotType? parseSpotType(Object? v) => switch (v) {
  'live' => SpotType.live,
  'challenge' => SpotType.challenge,
  'bac_countdown' => SpotType.bacCountdown,
  'new_content' => SpotType.newContent,
  'room' => SpotType.room,
  'personal' => SpotType.personal,
  'welcome_back' => SpotType.welcomeBack,
  'calendar' => SpotType.calendar,
  'video_series' => SpotType.videoSeries,
  'first_match' => SpotType.firstMatch,
  'join_channels' => SpotType.joinChannels,
  'play_bot' => SpotType.playBot,
  'new_world' => SpotType.newWorld,
  'night_battle' => SpotType.nightBattle,
  'bac_night' => SpotType.bacNight,
  'challenge_friend' => SpotType.challengeFriend,
  _ => null,
};

/// A count is shown only from this real number up (no "2 studying").
const spotMinCount = 10;

/// One spotlight slide. Text is drawn by the app from [titleKey] / [params]
/// (never baked into the image), so ar / fr / en switch at once.
class SpotSlide {
  const SpotSlide({
    required this.id,
    required this.type,
    required this.params,
    this.subject = FSubject.general,
    this.image,
    this.action,
    this.startsAt,
    this.endsAt,
    this.priority = 0,
  });

  final String id;
  final SpotType type;
  final Map<String, dynamic> params;
  final FSubject subject;

  /// WebP on the CDN (~40 KB), cached; null = drawn background only.
  final String? image;

  /// Deep link of the one action button.
  final String? action;
  final DateTime? startsAt, endsAt;
  final int priority;

  static SpotSlide? fromJson(Map<String, dynamic> j) {
    final type = parseSpotType(j['type']);
    if (type == null) return null;
    return SpotSlide(
      id: '${j['id'] ?? j['type']}',
      type: type,
      params: asMap(j['params']),
      subject: FSubject.parse(j['subject']),
      image: j['image'] is String ? j['image'] as String : null,
      action: j['action'] is String ? j['action'] as String : null,
      startsAt: parseTime(j['starts_at']),
      endsAt: parseTime(j['ends_at']),
      priority: j['priority'] is int ? j['priority'] as int : 0,
    );
  }
}

/// The spotlight rules (DESIGN_SPEC 6.1b): only slides in their time
/// window, none already acted on; a real game within 60 min goes first;
/// then by priority; max 1 personal; max 5. A brand-new student sees the
/// first match + join channels.
List<SpotSlide> orderSpotlight(
  List<SpotSlide> slides,
  DateTime now, {
  Set<String> actedOn = const {},
  bool newStudent = false,
  int max = 5,
}) {
  if (newStudent) {
    return [
      for (final s in slides)
        if (s.type == SpotType.firstMatch || s.type == SpotType.joinChannels)
          if (!actedOn.contains(s.id)) s,
    ];
  }
  bool live(SpotSlide s) =>
      isTimedSpot(s.type) &&
      s.startsAt != null &&
      s.startsAt!.difference(now).inMinutes <= 60 &&
      (s.endsAt == null || now.isBefore(s.endsAt!));
  final ok = [
    for (final s in slides)
      if (!actedOn.contains(s.id) &&
          s.type != SpotType.firstMatch &&
          s.type != SpotType.joinChannels &&
          (s.startsAt == null ||
              isTimedSpot(s.type) ||
              !now.isBefore(s.startsAt!)) &&
          (s.endsAt == null || now.isBefore(s.endsAt!)))
        s,
  ];
  ok.sort((a, b) {
    final la = live(a) ? 1 : 0, lb = live(b) ? 1 : 0;
    if (la != lb) return lb - la;
    return b.priority - a.priority;
  });
  final out = <SpotSlide>[];
  var personal = 0;
  for (final s in ok) {
    if (s.type == SpotType.personal && personal++ >= 1) continue;
    out.add(s);
    if (out.length >= max) break;
  }
  return out;
}

/// Play-Store-style hero at the top of Home (founder, build 15): full width
/// (page margin only), about 30 % of the screen height (compact since 6 Dec,
/// so «Today's challenge» and «Continue» stay on the first screen at text
/// 1.3), auto-advance every 5 s (paused on touch, off with
/// reduce motion, off when scrolled away), dots, swipe, one action per slide.
class SpotlightCarousel extends StatefulWidget {
  const SpotlightCarousel({
    super.key,
    required this.slides,
    required this.now,
    this.offline = false,
    this.onAction,
    this.extraAction,
  });

  final List<SpotSlide> slides;
  final DateTime now;

  /// Offline: slides from the saved home.json + cached images; live and
  /// room buttons say "needs internet".
  final bool offline;
  final ValueChanged<SpotSlide>? onAction;

  /// A small second action next to the slide's button (e.g. Night Battle
  /// «Remind me»), or null for none.
  final Widget? Function(SpotSlide slide)? extraAction;

  /// Hero height for a screen [screenHeight] high at [textScale]: 30 % of
  /// the screen, a little more for large text, kept between 200 and 360.
  static double heightFor(double screenHeight, double textScale) =>
      (screenHeight * 0.30 * textScale.clamp(1.0, 1.15)).clamp(200.0, 360.0);

  @override
  State<SpotlightCarousel> createState() => _SpotlightCarouselState();
}

class _SpotlightCarouselState extends State<SpotlightCarousel> {
  final _page = PageController();
  Timer? _timer;
  int _index = 0;
  bool _touching = false;
  double _h = 320;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void didUpdateWidget(SpotlightCarousel old) {
    super.didUpdateWidget(old);
    if (old.slides.length != widget.slides.length) {
      if (_index >= widget.slides.length) _index = 0;
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    final look = FhemtLook.of(context);
    // lite (polish 6): no auto-advance; the student swipes
    if (!look.animate || look.lite || widget.slides.length < 2) return;
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _tick());
  }

  void _tick() {
    if (!mounted || _touching || !_page.hasClients) return;
    // Scrolled away (collapsed): do not move what nobody sees.
    final pos = Scrollable.maybeOf(context)?.position.pixels ?? 0;
    if (pos > _h) return;
    final next = (_index + 1) % widget.slides.length;
    _page.animateToPage(
      next,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final slides = widget.slides;
    if (slides.isEmpty) return const SizedBox.shrink();
    _h = SpotlightCarousel.heightFor(
      MediaQuery.sizeOf(context).height,
      MediaQuery.textScalerOf(context).scale(14) / 14,
    );
    final look = FhemtLook.of(context);
    return Column(
      children: [
        Listener(
          onPointerDown: (_) => _touching = true,
          onPointerUp: (_) => _touching = false,
          onPointerCancel: (_) => _touching = false,
          child: SizedBox(
            height: _h,
            child: PageView.builder(
              key: const ValueKey('spotlight-pages'),
              controller: _page,
              itemCount: slides.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: KSpace.lg),
                child: Semantics(
                  label: s.slideOf(i + 1, slides.length),
                  child: _SlideCard(
                    slide: slides[i],
                    now: widget.now,
                    offline: widget.offline,
                    active: i == _index,
                    onAction: () => widget.onAction?.call(slides[i]),
                    extra: widget.extraAction?.call(slides[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (slides.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: KSpace.xs),
            child: Row(
              key: const ValueKey('spotlight-dots'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < slides.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _page.animateToPage(
                      i,
                      duration: look.d(FMotion.normal),
                      curve: FMotion.curveIn,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 6,
                      ),
                      child: AnimatedContainer(
                        duration: look.d(FMotion.normal),
                        width: i == _index ? 18 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: i == _index ? fc.text : fc.textFaint,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _SlideCard extends StatelessWidget {
  const _SlideCard({
    required this.slide,
    required this.now,
    required this.offline,
    required this.active,
    required this.onAction,
    this.extra,
  });

  final SpotSlide slide;
  final DateTime now;
  final bool offline, active;
  final VoidCallback onAction;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final g = GamesStrings.of(context);
    final p = slide.params;
    final colour = switch (slide.type) {
      SpotType.live when p['night'] == true => fc.night,
      SpotType.live => fc.live,
      SpotType.bacCountdown || SpotType.calendar => fc.brand,
      SpotType.challenge => fc.flame,
      SpotType.personal => flameColor(fc, 7),
      SpotType.firstMatch || SpotType.joinChannels => fc.brand,
      SpotType.nightBattle || SpotType.bacNight => fc.night,
      SpotType.playBot => fc.bot,
      SpotType.challengeFriend => fc.flame,
      _ => slide.subject == FSubject.general ? fc.brand : slide.subject.color,
    };
    final title = pickText(p['title'], s.lang);
    final count = realCount(p['count']);
    final shownCount = count != null && count >= spotMinCount ? count : null;
    final (kicker, headline, line, button) = switch (slide.type) {
      SpotType.live => (
        slide.startsAt == null
            ? s.liveNow
            : s.spotLiveAt(fTime(slide.startsAt!)),
        title,
        shownCount == null ? '' : s.registered(shownCount),
        slide.startsAt != null && now.isBefore(slide.startsAt!)
            ? s.remindMe
            : s.joinNow,
      ),
      SpotType.challenge => (
        s.spotChallenge,
        title,
        pickText(p['line'], s.lang),
        s.imIn,
      ),
      SpotType.bacCountdown => (
        s.bacClass,
        '${fNum(realCount(p['days']) ?? 0)} ${s.bacDaysLeftLabel}',
        pickText(p['line'], s.lang),
        s.start,
      ),
      SpotType.newContent => (
        s.spotNew,
        title,
        pickText(p['line'], s.lang),
        s.open,
      ),
      SpotType.room => (
        s.spotRoom,
        title,
        shownCount == null ? '' : s.studyingNow(shownCount),
        s.joinNow,
      ),
      SpotType.personal when p['kind'] == 'streak' => (
        s.streakSheetTitle,
        s.daysInRow(realCount(p['days']) ?? 0),
        s.celebrateLine,
        s.share,
      ),
      SpotType.personal => (
        s.spotFriendChallenge,
        title,
        pickText(p['line'], s.lang),
        s.play,
      ),
      SpotType.welcomeBack => (
        s.spotWelcomeBack,
        s.spotWelcomeBackLine,
        '',
        s.start,
      ),
      SpotType.calendar => (
        s.homeSchedule,
        title,
        pickText(p['line'], s.lang),
        s.revise,
      ),
      SpotType.videoSeries => (
        s.spotVideoSeries,
        title,
        pickText(p['line'], s.lang),
        s.watch,
      ),
      SpotType.firstMatch => (
        s.spotNew,
        s.spotFirstMatch,
        s.spotFirstMatchLine,
        s.start,
      ),
      SpotType.joinChannels => (s.myChannels, s.joinTitle, s.joinWhy, s.join),
      SpotType.playBot => (
        g.spotPlayBot,
        g.botName(realCount(p['level']) ?? 1),
        g.spotPlayBotLine,
        s.play,
      ),
      SpotType.newWorld => (
        g.spotNewWorld,
        '${g.world(realCount(p['n']) ?? 1)}${title.isEmpty ? '' : ' · $title'}',
        g.spotNewWorldLine,
        s.play,
      ),
      SpotType.nightBattle || SpotType.bacNight => (
        slide.type == SpotType.bacNight ? g.spotBacNight : s.nightBattle,
        title,
        slide.startsAt == null ? '' : g.spotTonightAt(fTime(slide.startsAt!)),
        slide.startsAt != null && now.isBefore(slide.startsAt!)
            ? g.spotOpenLobby
            : s.joinNow,
      ),
      SpotType.challengeFriend => (
        s.challengeFriend,
        g.spotDuelHeadline,
        g.spotDuelLine,
        g.spotDuelButton,
      ),
    };
    final mmss = _countdown(slide, now);
    final needsNet =
        offline &&
        (isTimedSpot(slide.type) ||
            slide.type == SpotType.room ||
            slide.type == SpotType.challengeFriend);
    return ClipRRect(
      borderRadius: BorderRadius.circular(KRadius.card),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _SlideArt(
            colour: colour,
            icon: _icon(slide),
            zoom: active,
            image: slide.image,
          ),
          // Scrim (bottom up) so the app-drawn text always reads on the
          // picture; the top of the picture stays clear.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.0, 0.35, 1.0],
                colors: [
                  FPalette.shade.withValues(alpha: 0.0),
                  FPalette.shade.withValues(alpha: 0.18),
                  FPalette.shade.withValues(alpha: 0.78),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(KSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The text block sits at the bottom; when it is too tall
                // (long French, large text) it is scaled down, never cut.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Align(
                      alignment: AlignmentDirectional.bottomStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.bottomStart,
                        child: SizedBox(
                          width: box.maxWidth,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  if (isTimedSpot(slide.type) &&
                                      (slide.type == SpotType.live ||
                                          mmss != null)) ...[
                                    _PulseDot(color: fc.live),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    child: Text(
                                      kicker,
                                      maxLines: 2,
                                      style: FType.label.copyWith(
                                        color: FPalette.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                headline,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: FType.headline.copyWith(
                                  color: FPalette.white,
                                ),
                              ),
                              if (line.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  line,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: FType.small.copyWith(
                                    color: FPalette.white.withValues(alpha: 0.92),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: KSpace.sm),
                Row(
                  children: [
                    Flexible(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: FPalette.white,
                          foregroundColor: FPalette.ink,
                          minimumSize: const Size(48, 44),
                        ),
                        onPressed: needsNet ? null : onAction,
                        child: Text(
                          needsNet ? s.needsInternet : button,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (extra != null && !needsNet) ...[
                      const SizedBox(width: KSpace.sm),
                      Flexible(child: extra!),
                    ],
                    if (mmss != null) ...[
                      const SizedBox(width: KSpace.md),
                      Flexible(
                        child: Text(
                          s.startsIn(mmss),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FType.number(14, color: FPalette.white),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String? _countdown(SpotSlide s, DateTime now) {
    if (!isTimedSpot(s.type) || s.startsAt == null) return null;
    final d = s.startsAt!.difference(now);
    if (d.isNegative || d.inMinutes >= 60) return null;
    final m = d.inMinutes.toString().padLeft(2, '0');
    final sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  static IconData _icon(SpotSlide s) => switch (s.type) {
    SpotType.live => Icons.sensors_rounded,
    SpotType.challenge => Icons.emoji_events_rounded,
    SpotType.bacCountdown => Icons.hourglass_bottom_rounded,
    SpotType.newContent => Icons.auto_awesome_rounded,
    SpotType.room => Icons.groups_rounded,
    SpotType.personal => Icons.local_fire_department_rounded,
    SpotType.welcomeBack => Icons.waving_hand_rounded,
    SpotType.calendar => Icons.event_rounded,
    SpotType.videoSeries => Icons.smart_display_rounded,
    SpotType.firstMatch => Icons.sports_esports_rounded,
    SpotType.joinChannels => Icons.forum_rounded,
    SpotType.playBot => Icons.smart_toy_rounded,
    SpotType.newWorld => Icons.map_rounded,
    SpotType.nightBattle => Icons.nightlight_round,
    SpotType.bacNight => Icons.local_fire_department_rounded,
    SpotType.challengeFriend => Icons.sports_kabaddi_rounded,
  };
}

/// Slide background: the CDN WebP when present (cached; not in the
/// gallery), else a drawn gradient with a big icon. Slow zoom on the
/// active slide unless reduce motion.
class _SlideArt extends StatelessWidget {
  const _SlideArt({
    required this.colour,
    required this.icon,
    required this.zoom,
    this.image,
  });

  final Color colour;
  final IconData icon;
  final bool zoom;

  /// CDN path of the slide's picture (WebP, no text in it). null, offline
  /// or broken -> the colour + icon art below.
  final String? image;

  @override
  Widget build(BuildContext context) {
    final look = FhemtLook.of(context);
    final plain = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            colour,
            HSLColor.fromColor(colour).withLightness(0.22).toColor(),
          ],
        ),
      ),
      child: Align(
        alignment: AlignmentDirectional.topEnd,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(
            end: KSpace.lg,
            top: KSpace.lg,
          ),
          child: Icon(
            icon,
            size: 96,
            color: FPalette.white.withValues(alpha: 0.22),
          ),
        ),
      ),
    );
    final path = image;
    final art = path == null || path.isEmpty
        ? plain
        : FutureBuilder<Uint8List?>(
            future: SpotImageCache.load(
              path.startsWith('https://') ? path : '$cdnBaseUrl$path',
            ),
            builder: (_, snap) {
              final bytes = snap.data;
              if (bytes == null) return plain;
              // decoded at the card's size, not the file's (memory)
              final mq = MediaQuery.of(context);
              final dpr = look.lite
                  ? mq.devicePixelRatio.clamp(1.0, 1.5)
                  : mq.devicePixelRatio.clamp(1.0, 2.5);
              return Image.memory(
                bytes,
                cacheWidth: (mq.size.width * dpr).round(),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => plain,
              );
            },
          );
    // lite: no 6 s slow zoom (a full-width repaint every frame)
    if (!look.animate || !zoom || look.lite) return art;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 1.06),
      duration: const Duration(seconds: 6),
      builder: (context, v, child) => Transform.scale(scale: v, child: child),
      child: art,
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: FMotion.pulse,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (FhemtLook.of(context).animate) {
      _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 1.0, end: 0.35).animate(_c),
    child: Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}

/// The small second action of a slide (on the dark scrim), e.g. Night
/// Battle «Remind me» / «Reminder 20:20 ✓». [onPressed] null = a plain
/// state label.
class SpotSideButton extends StatelessWidget {
  const SpotSideButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: OutlinedButton.styleFrom(
      foregroundColor: FPalette.white,
      disabledForegroundColor: FPalette.white,
      side: BorderSide(color: FPalette.white.withValues(alpha: 0.7)),
      minimumSize: const Size(48, 44),
      padding: const EdgeInsets.symmetric(horizontal: KSpace.md),
    ),
    onPressed: onPressed,
    icon: Icon(icon, size: 18),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}
