import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../fhemt_strings.dart';
import '../models.dart';
import '../tokens.dart';

/// Where the student stopped reading, as the feed sees it at open.
class FeedReadMark {
  const FeedReadMark(this.at, [this.post]);
  final DateTime at;
  final String? post;

  bool covers(ChannelPost p) => !p.at.isAfter(at) || p.id == post;
}

/// A channel never opened counts only its last 48 hours as new (same rule
/// as the unread badges: ChannelReadStore.firstLook).
const feedFirstLook = Duration(hours: 48);

bool feedPostUnread(ChannelPost p, FeedReadMark? mark, DateTime now) {
  if (p.at.isAfter(now)) return false;
  if (mark == null) return p.at.isAfter(now.subtract(feedFirstLook));
  return !mark.covers(p);
}

/// The channel's posts like WhatsApp (channels brief A1, A3-A6):
/// - opens at the first unread post with a "New messages" line above it;
///   all read -> opens at the newest post (bottom). No scrolling by hand.
/// - a reversed list with its centre at that line: the screen is placed
///   without measuring any post, and posts or sizes changing above or below
///   never move what the student is looking at; posts are built lazily as
///   they come into view (older ones on scroll up).
/// - a post counts as read when at least half of it (or half the screen
///   for a tall post) was on screen: [onSeen] gets the newest such post.
/// - scrolled up: a round "↓" button with the number of unread posts
///   below; tap = smooth scroll to the newest.
/// - new posts while inside: at the bottom -> smooth scroll to show them;
///   scrolled up -> nothing moves, only the number changes.
class ChannelFeedList extends StatefulWidget {
  const ChannelFeedList({
    super.key,
    required this.posts,
    required this.now,
    required this.postBuilder,
    this.openMark,
    this.tracking = false,
    this.onSeen,
    this.bottomPadding = KSpace.xl,
  });

  /// Oldest first.
  final List<ChannelPost> posts;
  final DateTime now;
  final Widget Function(BuildContext context, ChannelPost post) postBuilder;

  /// The read mark when the channel was opened (fixed for this visit:
  /// the "New messages" line stays where it was, like WhatsApp).
  final FeedReadMark? openMark;

  /// Read marks are kept (false = the design gallery: no line, no marks).
  final bool tracking;
  final ValueChanged<ChannelPost>? onSeen;
  final double bottomPadding;

  @override
  State<ChannelFeedList> createState() => ChannelFeedListState();
}

class ChannelFeedListState extends State<ChannelFeedList> {
  static const _centerKey = ValueKey('channel-feed-center');

  /// Space left above the "New messages" line at open (a bit of the post
  /// before shows, so the student sees where they are).
  static const headroom = 56.0;

  _FeedScrollController? _controller;
  final _viewportKey = GlobalKey();
  final Map<int, BuildContext> _slots = {};

  /// The newest post on screen before the line at open (null = none):
  /// posts after it are below the centre.
  DateTime? _boundaryAt;
  bool _hadUnread = false;
  String? _dividerId;

  /// The newest post seen in this visit (or the open mark).
  FeedReadMark? _seen;
  bool _atBottom = true;
  bool _checkQueued = false;

  ScrollController? get controller => _controller;

  @override
  void initState() {
    super.initState();
    _seen = widget.openMark;
    _placeBoundary();
  }

  void _placeBoundary() {
    final posts = widget.posts;
    final first = widget.tracking
        ? _firstUnread(posts, widget.openMark, widget.now)
        : null;
    _hadUnread = first != null;
    _dividerId = first == null ? null : posts[first].id;
    final b = first ?? posts.length;
    _boundaryAt = b == 0 ? null : posts[b - 1].at;
  }

  static int? _firstUnread(
    List<ChannelPost> posts,
    FeedReadMark? mark,
    DateTime now,
  ) {
    for (var i = 0; i < posts.length; i++) {
      if (feedPostUnread(posts[i], mark, now)) return i;
    }
    return null;
  }

  /// Index of the first post below the centre.
  int get _boundary {
    final at = _boundaryAt;
    if (at == null) return 0;
    final i = widget.posts.indexWhere((p) => p.at.isAfter(at));
    return i < 0 ? widget.posts.length : i;
  }

  /// Unread posts after what was seen (the "↓ N" number).
  int get unreadBelow {
    var n = 0;
    for (final p in widget.posts) {
      if (feedPostUnread(p, _seen, widget.now)) n++;
    }
    return n;
  }

  bool get atBottom => _atBottom;

  @override
  void didUpdateWidget(ChannelFeedList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.posts.isEmpty && widget.posts.isNotEmpty) {
      _placeBoundary();
    }
    final grew = widget.posts.isNotEmpty &&
        (old.posts.isEmpty || widget.posts.last.id != old.posts.last.id);
    if (grew && old.posts.isNotEmpty && _atBottom) {
      // new posts and the student was at the newest: show them smoothly
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _controller;
        if (!mounted || c == null || !c.hasClients) return;
        c.animateTo(
          c.position.minScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      });
    }
    _queueCheck();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------- seen

  void _queueCheck() {
    if (_checkQueued) return;
    _checkQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkQueued = false;
      if (mounted) _check();
    });
  }

  void _check() {
    final c = _controller;
    final vp = _viewportKey.currentContext?.findRenderObject();
    if (c == null || !c.hasClients || vp is! RenderBox || !vp.hasSize) return;
    final pos = c.position;
    final bottom = pos.pixels - pos.minScrollExtent < 48;
    if (bottom != _atBottom) setState(() => _atBottom = bottom);
    if (!widget.tracking) return;
    final h = vp.size.height;
    var newest = -1;
    for (final e in _slots.entries) {
      final box = e.value.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: vp).dy;
      final ht = box.size.height;
      final shown =
          (top + ht).clamp(0.0, h) - top.clamp(0.0, h);
      final need = math.min(ht * 0.5, h * 0.5);
      if (shown > 0 && shown >= need && e.key > newest) newest = e.key;
    }
    if (newest < 0 || newest >= widget.posts.length) return;
    final p = widget.posts[newest];
    final seen = _seen;
    if (seen != null && seen.covers(p)) return;
    setState(() => _seen = FeedReadMark(p.at, p.id));
    widget.onSeen?.call(p);
  }

  /// "↓": to the newest post (a far jump first, then a short smooth one).
  Future<void> jumpToNewest() async {
    final c = _controller;
    if (c == null || !c.hasClients) return;
    final pos = c.position;
    final h = pos.viewportDimension;
    if (pos.pixels - pos.minScrollExtent > h * 3) {
      c.jumpTo(pos.minScrollExtent + h);
    }
    await c.animateTo(
      c.position.minScrollExtent,
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
    );
  }

  // --------------------------------------------------------- build

  Widget _item(BuildContext context, int i) {
    final p = widget.posts[i];
    final prev = i == 0 ? null : widget.posts[i - 1];
    final day = DateTime(p.at.year, p.at.month, p.at.day);
    final showDay =
        prev == null ||
        DateTime(prev.at.year, prev.at.month, prev.at.day) != day;
    return Column(
      key: ValueKey('post-row-${p.id}'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showDay) _DayChip(day: day, now: widget.now),
        if (_hadUnread && p.id == _dividerId) const NewPostsDivider(),
        _Slot(
          index: i,
          slots: _slots,
          child: widget.postBuilder(context, p),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.posts.length;
    final b = _boundary.clamp(0, n);
    return LayoutBuilder(
      builder: (context, box) {
        _controller ??= _FeedScrollController(
          initialScrollOffset: _hadUnread
              ? -math.max(0.0, box.maxHeight - headroom)
              : 0.0,
        );
        final below = n - b;
        final list = NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _queueCheck();
            return false;
          },
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (_) {
              _queueCheck();
              return false;
            },
            child: CustomScrollView(
              key: _viewportKey,
              controller: _controller,
              reverse: true,
              center: _centerKey,
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(height: widget.bottomPadding),
                ),
                // below the centre, going down: the posts after the line
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _item(context, b + i),
                    childCount: below,
                    findChildIndexCallback: (key) => _indexOf(key, b, false),
                  ),
                ),
                // above the centre, going up: older posts
                SliverList(
                  key: _centerKey,
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _item(context, b - 1 - i),
                    childCount: b,
                    findChildIndexCallback: (key) => _indexOf(key, b, true),
                  ),
                ),
                const SliverToBoxAdapter(child: SizedBox(height: KSpace.sm)),
              ],
            ),
          ),
        );
        final unread = widget.tracking ? unreadBelow : 0;
        _queueCheck();
        return Stack(
          children: [
            Positioned.fill(child: list),
            PositionedDirectional(
              end: KSpace.lg,
              bottom: KSpace.lg,
              child: AnimatedScale(
                scale: _atBottom ? 0 : 1,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: JumpDownButton(
                  count: unread,
                  onTap: _atBottom ? null : jumpToNewest,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  int? _indexOf(Key key, int b, bool above) {
    if (key is! ValueKey<String>) return null;
    final id = key.value.replaceFirst('post-row-', '');
    final i = widget.posts.indexWhere((p) => p.id == id);
    if (i < 0) return null;
    if (above) return i < b ? b - 1 - i : null;
    return i >= b ? i - b : null;
  }
}

/// Registers its post's context while built (for the "seen" check).
class _Slot extends StatefulWidget {
  const _Slot({required this.index, required this.slots, required this.child});
  final int index;
  final Map<int, BuildContext> slots;
  final Widget child;

  @override
  State<_Slot> createState() => _SlotState();
}

class _SlotState extends State<_Slot> {
  @override
  void initState() {
    super.initState();
    widget.slots[widget.index] = context;
  }

  @override
  void didUpdateWidget(_Slot oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.index != widget.index) {
      if (identical(old.slots[old.index], context)) {
        old.slots.remove(old.index);
      }
      widget.slots[widget.index] = context;
    }
  }

  @override
  void dispose() {
    if (identical(widget.slots[widget.index], context)) {
      widget.slots.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The day of the posts below ("Today", "Yesterday", "12/12").
class _DayChip extends StatelessWidget {
  const _DayChip({required this.day, required this.now});
  final DateTime day, now;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    final today = DateTime(now.year, now.month, now.day);
    final label = day == today
        ? s.today
        : today.difference(day).inDays == 1
        ? s.yesterday
        : '${day.day}/${day.month}';
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: KSpace.sm),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          color: fc.surfaceRaised,
          borderRadius: BorderRadius.circular(FRadius.pill),
        ),
        child: Text(label, style: FType.caption.copyWith(color: fc.textSoft)),
      ),
    );
  }
}

/// «New messages»: a quiet full-width band above the first unread post.
class NewPostsDivider extends StatelessWidget {
  const NewPostsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KSpace.sm),
      child: Row(
        children: [
          Expanded(child: Divider(color: fc.tint(fc.brand, 0.5), height: 1)),
          Flexible(
            flex: 0,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: KSpace.sm),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: fc.tint(fc.brand, 0.16),
                borderRadius: BorderRadius.circular(FRadius.pill),
              ),
              child: Text(
                s.newPosts,
                textAlign: TextAlign.center,
                style: FType.caption.copyWith(
                  color: fc.brandText,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          Expanded(child: Divider(color: fc.tint(fc.brand, 0.5), height: 1)),
        ],
      ),
    );
  }
}

/// Round "↓" with the number of unread posts below (none = no number).
class JumpDownButton extends StatelessWidget {
  const JumpDownButton({super.key, required this.count, this.onTap});
  final int count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fc = context.fc;
    final s = FhemtStrings.of(context);
    return Semantics(
      button: true,
      label: s.toNewest(count),
      excludeSemantics: true,
      child: SizedBox(
        width: 52,
        height: 56,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomCenter,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: fc.surfaceRaised,
                shape: BoxShape.circle,
                border: Border.all(color: fc.hairline),
                boxShadow: const [
                  BoxShadow(
                    color: FPalette.shadow16,
                    blurRadius: 8,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onTap,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.keyboard_double_arrow_down_rounded,
                      color: fc.text,
                    ),
                  ),
                ),
              ),
            ),
            if (count > 0)
              PositionedDirectional(
                top: -4,
                end: -2,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 22),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: fc.brand,
                    borderRadius: BorderRadius.circular(FRadius.pill),
                  ),
                  child: Text(
                    count > 99 ? '99+' : fNum(count),
                    textAlign: TextAlign.center,
                    style: FType.caption.copyWith(
                      color: FhemtColors.onColor(fc.brand),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Places the list at its first layout without a visible jump: an opening
/// position past the end (few unread posts, shorter than the screen) is
/// pulled back inside during that same layout, so the newest post sits at
/// the bottom and older ones fill the screen above.
class _FeedScrollController extends ScrollController {
  _FeedScrollController({super.initialScrollOffset});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _FeedScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
  );
}

class _FeedScrollPosition extends ScrollPositionWithSingleContext {
  _FeedScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.oldPosition,
    super.debugLabel,
  });

  bool _placed = false;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (!_placed && !haveDimensions) {
      _placed = true;
      final c = pixels.clamp(minScrollExtent, maxScrollExtent);
      if (c != pixels) {
        correctPixels(c);
        return false;
      }
    }
    return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
  }
}
