import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';
import 'fhemt/look.dart';
import 'fhemt/tokens.dart';

/// The ONE responsive helper set (docs/claude/RESPONSIVE_PASS.md), Material 3
/// window size classes from the window WIDTH (MediaQuery.sizeOf):
///   compact  < 600 dp  phones (portrait): the phone layout, unchanged
///   medium   600-840   tablets, big foldables: content max width, rail
///   expanded >= 840    laptops, tablets in landscape, phones in landscape:
///                      rail, content centred with a max width
/// Everything on a phone stays as it was: every helper below returns its
/// child untouched on compact.
enum SizeClass {
  compact,
  medium,
  expanded;

  bool get isCompact => this == compact;
  bool get isWide => this != compact;
}

SizeClass sizeClassFor(double width) => width < KBreakpoints.medium
    ? SizeClass.compact
    : width < KBreakpoints.expanded
    ? SizeClass.medium
    : SizeClass.expanded;

/// The window's size class (rebuilds only when the window size changes).
SizeClass sizeClassOf(BuildContext context) =>
    sizeClassFor(MediaQuery.sizeOf(context).width);

/// Widths used by the helpers (dp).
abstract final class KResponsive {
  /// Forms, onboarding, settings, cards, quiz, sheets as dialogs.
  static const double form = KBreakpoints.formMaxWidth;

  /// Lesson text (~70 characters a line at the body size).
  static const double reading = KBreakpoints.readingMaxWidth;

  /// Pages with shelves / grids (Home, Study, Play): wider, more items.
  static const double wide = KBreakpoints.wideMaxWidth;

  /// Main buttons on wide screens.
  static const double button = KBreakpoints.buttonMaxWidth;

  /// The phone-shaped centre area (Reels, cards, games).
  static const double phone = KBreakpoints.phoneFrameWidth;

  /// Bottom sheets shown as centred dialogs.
  static const double sheet = KBreakpoints.sheetMaxWidth;
}

/// Space on each side that centres [maxWidth] inside [width] (0 if it fits).
double centerInset(double width, double maxWidth) =>
    math.max(0, (width - maxWidth) / 2);

/// How many items of [itemWidth] (+ [gap] between them) fit in [width]
/// (at least [min], at most [max]): wider screens show MORE items, never
/// bigger ones.
int gridColumns(
  double width, {
  required double itemWidth,
  double gap = 0,
  int min = 1,
  int? max,
}) {
  final n = ((width + gap) / (itemWidth + gap)).floor();
  return n.clamp(min, max ?? math.max(min, n));
}

/// [child] centred at the top with at most [maxWidth]; on narrow screens it
/// simply fills the width. Use it for whole pages and for boxes in them.
class MaxWidthBox extends StatelessWidget {
  const MaxWidthBox({
    super.key,
    required this.child,
    this.maxWidth = KResponsive.form,
    this.alignment = AlignmentDirectional.topCenter,
  });

  final Widget child;
  final double maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// A whole page body: unchanged on a phone; on wider windows centred with
/// at most [maxWidth] (form width by default).
class ResponsivePage extends StatelessWidget {
  const ResponsivePage({
    super.key,
    required this.child,
    this.maxWidth = KResponsive.form,
    this.alignment = AlignmentDirectional.topCenter,
  });

  final Widget child;
  final double maxWidth;

  /// topCenter for pages; topStart when the column sits under left-aligned
  /// (right-aligned in Arabic) titles and chips, like Home's plan card.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => sizeClassOf(context).isCompact
      ? child
      : MaxWidthBox(maxWidth: maxWidth, alignment: alignment, child: child);
}

/// A sliver centred with at most [maxWidth] (side padding grows with the
/// window, so the whole window still scrolls with the wheel / a finger).
class SliverMaxWidth extends StatelessWidget {
  const SliverMaxWidth({
    super.key,
    required this.sliver,
    this.maxWidth = KResponsive.form,
  });

  final Widget sliver;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, c) {
      final inset = centerInset(c.crossAxisExtent, maxWidth);
      return inset == 0
          ? sliver
          : SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              sliver: sliver,
            );
    },
  );
}

/// Padding that centres a scroll view's content at [maxWidth] inside a box
/// [width] wide, plus [base] (use it on ListView / SingleChildScrollView
/// padding so the scroll bar and the wheel cover the whole window).
EdgeInsets centeredPadding(
  double width, {
  double maxWidth = KResponsive.form,
  EdgeInsets base = EdgeInsets.zero,
}) {
  final inset = centerInset(width, maxWidth + base.horizontal);
  return base.copyWith(left: base.left + inset, right: base.right + inset);
}

/// A main button: full width on a phone (as before); on wider windows at
/// most [maxWidth] and centred, never stretched across a laptop.
class ResponsiveButtonWidth extends StatelessWidget {
  const ResponsiveButtonWidth({
    super.key,
    required this.child,
    this.maxWidth = KResponsive.button,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => sizeClassOf(context).isCompact
      ? child
      : Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        );
}

/// Reels, cards, games: on a phone the page itself. On wider windows a
/// phone-shaped area in the middle ([width] wide, full height) on a calm
/// tinted background; inside it the page sees a phone-sized screen
/// (MediaQuery size), so it keeps its phone layout.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({
    super.key,
    required this.child,
    this.width = KResponsive.phone,
  });

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    if (sizeClassFor(mq.size.width).isCompact) return child;
    final fc = context.fc;
    final lite = FhemtLook.of(context).lite;
    return ColoredBox(
      color: phoneFrameBackground(fc),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = math.min(width, box.maxWidth);
          // a gap above and below only when the window is tall enough
          final gap = box.maxHeight >= 700 ? KSpace.lg : 0.0;
          final h = math.max(0.0, box.maxHeight - 2 * gap);
          final radius = gap == 0 ? 0.0 : KRadius.sheet;
          return Center(
            child: Container(
              key: const ValueKey('phone-frame'),
              width: w,
              height: h,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: fc.bg,
                borderRadius: BorderRadius.circular(radius),
                border: Border.all(color: fc.hairline),
                boxShadow: lite ? null : FElev.float(fc),
              ),
              child: MediaQuery(
                data: mq.copyWith(
                  size: Size(w, h),
                  padding: gap == 0 ? mq.padding : EdgeInsets.zero,
                  viewPadding: gap == 0 ? mq.viewPadding : EdgeInsets.zero,
                ),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The calm background around a [PhoneFrame] (6 % brand over the sunken
/// neutral: docs/claude/COLOURS.md calm palette).
Color phoneFrameBackground(FhemtColors fc) =>
    Color.alphaBlend(fc.brand.withValues(alpha: 0.06), fc.surfaceSunken);

/// Opens a bottom sheet: on phones and tablets exactly showModalBottomSheet
/// (Material 3 keeps it at most 640 wide); on expanded
/// windows (laptops) the same content as a centred dialog (at most
/// [KResponsive.sheet] wide, 85 % of the window high).
Future<T?> showFSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  Color? backgroundColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  RouteSettings? routeSettings,
}) {
  if (sizeClassOf(context) != SizeClass.expanded) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      isScrollControlled: isScrollControlled,
      useRootNavigator: useRootNavigator,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      useSafeArea: useSafeArea,
      backgroundColor: backgroundColor,
      shape: shape,
      clipBehavior: clipBehavior,
      constraints: constraints,
      routeSettings: routeSettings,
    );
  }
  final theme = Theme.of(context);
  final fill =
      backgroundColor ??
      theme.bottomSheetTheme.modalBackgroundColor ??
      theme.bottomSheetTheme.backgroundColor ??
      theme.colorScheme.surfaceContainerLow;
  return showDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: isDismissible,
    routeSettings: routeSettings,
    builder: (dialogContext) {
      final size = MediaQuery.sizeOf(dialogContext);
      return Dialog(
        key: const ValueKey('fsheet-dialog'),
        backgroundColor: fill,
        insetPadding: const EdgeInsets.all(KSpace.lg),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KRadius.sheet),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints.tightFor(
            width: math.min(KResponsive.sheet, size.width - 2 * KSpace.lg),
          ).copyWith(maxHeight: size.height * 0.85),
          // the content was made for a sheet: as wide as the dialog, at
          // most as high as it needs
          child: Builder(builder: builder),
        ),
      );
    },
  );
}
