import 'package:flutter/material.dart';

import '../core/l10n/locale_controller.dart';
import '../core/logging/logger.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/tokens.dart';
import '../l10n/app_localizations.dart';
import '../ui/max_width.dart';
import 'block_style.dart';
import 'block_view.dart';

/// Reports the first visible block id and how far the student is (0..1).
typedef BlockPositionCallback = void Function(String blockId, double progress);

/// A lesson = the student blocks in one scroll view (CONTENT_FORMAT 5.1).
/// The lesson language decides direction and block labels, independent of
/// the UI. Knows which block is on top (resume, MASTER_PLAN 7.7) and can
/// jump to a block id; ids are the same in every language, so the place is
/// kept when the language or the text size changes.
class LessonView extends StatefulWidget {
  const LessonView({
    super.key,
    required this.blocks,
    required this.language,
    this.scale = 1.0,
    this.initialBlockId,
    this.onPosition,
    this.header,
    this.footer,
    this.onBlockLongPress,
    this.afterBlock,
  });

  final List<Map<String, dynamic>> blocks;
  final String language;
  final double scale;
  final String? initialBlockId;
  final BlockPositionCallback? onPosition;
  final Widget? header;
  final Widget? footer;

  /// Long-press on a block (e.g. "report a mistake" in this block).
  final ValueChanged<String>? onBlockLongPress;

  /// Optional widget shown after block [index] (Phase 2 check questions
  /// inside the lesson). null = nothing, as before.
  final Widget? Function(BuildContext context, int index)? afterBlock;

  @override
  State<LessonView> createState() => LessonViewState();
}

class LessonViewState extends State<LessonView> {
  final _scroll = ScrollController();
  final _content = GlobalKey();
  final _keys = <int, GlobalKey>{};
  String? _currentId;

  /// Blocks built so far. A long lesson (100+ blocks with formulas and
  /// figures) is built a few blocks per frame instead of all in the first
  /// one: on a 2 GB phone the old single first frame took seconds ("app
  /// not responding"). The top of the lesson shows at once.
  static const firstBlocks = 12;
  static const blocksPerFrame = 6;
  late int _built;
  bool _growing = false;

  /// The widgets of the blocks already built, reused while the lesson
  /// grows (otherwise each new frame would rebuild every block above).
  /// Cleared whenever the lesson, its language/size or the theme change.
  final _slots = <int, List<Widget>>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _slots.clear();
  }

  bool get _allBuilt => _built >= widget.blocks.length;

  void _grow() {
    if (_growing || _allBuilt) return;
    _growing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _growing = false;
      if (!mounted || _allBuilt) return;
      setState(() {
        _built = (_built + blocksPerFrame).clamp(0, widget.blocks.length);
      });
      _grow();
    });
  }

  int _indexOf(String? id) =>
      id == null ? -1 : widget.blocks.indexWhere((b) => '${b['id']}' == id);

  /// The block at the top of the screen (null until the first scroll/jump).
  String? get currentBlockId => _currentId;

  @override
  void initState() {
    super.initState();
    // Open-time measure for cheap phones (lead decision on issue #8).
    final watch = Stopwatch()..start();
    final count = widget.blocks.length;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => appLog.info(
        'lesson view: $count blocks, first frame ${watch.elapsedMilliseconds} ms',
      ),
    );
    final id = widget.initialBlockId;
    // the resume block (and a screen below it) is in the first frame
    _built = (_indexOf(id) + 4)
        .clamp(firstBlocks, firstBlocks + widget.blocks.length)
        .clamp(0, widget.blocks.length);
    _grow();
    if (id != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => jumpToBlock(id));
    }
  }

  @override
  void didUpdateWidget(LessonView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.afterBlock == null && widget.afterBlock != null) _keepPlace();
    _slots.clear();
    if (_built > widget.blocks.length) _built = widget.blocks.length;
    _grow();
    final id = _currentId;
    if (id != null &&
        (oldWidget.language != widget.language ||
            oldWidget.scale != widget.scale)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => jumpToBlock(id));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Clips arrived while the lesson is open: the block being read stays
  /// where it is on the screen.
  void _keepPlace() {
    if (!_scroll.hasClients || _scroll.offset <= 0) return;
    double? top(int i) {
      final box = _keys[i]?.currentContext?.findRenderObject();
      final content = _content.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || content is! RenderBox) return null;
      return box.localToGlobal(Offset.zero, ancestor: content).dy;
    }

    var at = -1;
    for (var i = 0; i < _built; i++) {
      final y = top(i);
      if (y == null) continue;
      if (y > _scroll.offset && at >= 0) break;
      at = i;
    }
    final before = at < 0 ? null : top(at);
    if (before == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final after = mounted && _scroll.hasClients ? top(at) : null;
      if (after == null || after == before) return;
      _scroll.jumpTo((_scroll.offset + after - before).clamp(0, _scroll.position.maxScrollExtent));
    });
  }

  GlobalKey _keyFor(int index) => _keys.putIfAbsent(index, GlobalKey.new);

  /// Puts block [id] at the top of the screen (no-op if it does not exist).
  void jumpToBlock(String id, [int tries = 0]) {
    if (!mounted) return;
    final index = widget.blocks.indexWhere((b) => '${b['id']}' == id);
    if (index >= _built) {
      // not built yet: build up to it, then jump
      setState(() => _built = (index + 4).clamp(0, widget.blocks.length));
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => jumpToBlock(id, tries),
      );
      return;
    }
    final target = index < 0 ? null : _keys[index]?.currentContext;
    if (target == null) return;
    // Crash fix ("RenderBox was not laid out"): wait until the block and
    // the scroll view have a size; give up quietly after a few frames.
    final box = target.findRenderObject();
    final laidOut = box is RenderBox && box.hasSize && _scroll.hasClients;
    if (!laidOut) {
      if (tries < 5) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => jumpToBlock(id, tries + 1),
        );
      }
      return;
    }
    try {
      Scrollable.ensureVisible(target);
    } catch (_) {
      return; // reading position is a comfort, never a crash
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    if (!mounted || !_scroll.hasClients) return;
    final content = _content.currentContext?.findRenderObject();
    if (content is! RenderBox) return;
    final top = _scroll.offset;
    String? found;
    for (var i = 0; i < widget.blocks.length; i++) {
      final box = _keys[i]?.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero, ancestor: content).dy;
      if (y + box.size.height > top + 1) {
        found = '${widget.blocks[i]['id']}';
        break;
      }
    }
    if (found == null) return;
    final max = _scroll.position.maxScrollExtent;
    final progress = max <= 0 ? 1.0 : (top / max).clamp(0.0, 1.0).toDouble();
    _currentId = found;
    widget.onPosition?.call(found, progress);
  }

  @override
  Widget build(BuildContext context) {
    final lang = supportedLanguageCodes.contains(widget.language)
        ? widget.language
        : fallbackLanguageCode;
    final style = BlockStyle(
      language: lang,
      scale: widget.scale,
      kc: context.kc,
      labels: lookupAppLocalizations(Locale(lang)),
      base: Theme.of(context).textTheme.bodyLarge ?? const TextStyle(),
    );
    // the footer is app UI (buttons): it keeps the app's direction. The
    // header follows the lesson (its title); app UI inside it sets its own.
    final appDir = Directionality.of(context);
    final header = widget.header;
    final footer = widget.footer;
    return Directionality(
      textDirection: style.direction,
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (_) {
          _measure();
          return false;
        },
        child: SingleChildScrollView(
          controller: _scroll,
          child: KeyedSubtree(
            key: _content,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                KSpace.lg,
                KSpace.md,
                KSpace.lg,
                KSpace.xxl * 3,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (header != null) MaxWidth(child: header),
                  for (var i = 0; i < _built; i++)
                    ..._slots.putIfAbsent(i, () => _slot(context, i, style)),
                  if (footer != null && _allBuilt)
                    MaxWidth(
                      child: Directionality(
                        textDirection: appDir,
                        child: footer,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _slot(BuildContext context, int i, BlockStyle style) => [
    KeyedSubtree(
      key: _keyFor(i),
      child: MaxWidth(
        child: Padding(
          padding: const EdgeInsets.only(bottom: KSpace.md),
          child: GestureDetector(
            onLongPress: widget.onBlockLongPress == null
                ? null
                : () => widget.onBlockLongPress!('${widget.blocks[i]['id']}'),
            child: BlockView(
              key: ValueKey<String>('${widget.blocks[i]['id']}'),
              block: widget.blocks[i],
              style: style,
            ),
          ),
        ),
      ),
    ),
    if (widget.afterBlock?.call(context, i) case final extra?)
      MaxWidth(
        child: Padding(
          padding: const EdgeInsets.only(bottom: KSpace.md),
          child: extra,
        ),
      ),
  ];
}
