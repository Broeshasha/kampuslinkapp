import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/theme/tokens.dart';
import 'package:kampuslink/ui/max_width.dart';
import 'package:kampuslink/ui/responsive.dart';

/// The shared responsive helpers (lib/ui/responsive.dart): phones unchanged,
/// wide windows centred / framed / sheets as dialogs.
void main() {
  Future<void> pumpAt(WidgetTester t, Size size, Widget child) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  }

  test('size classes from the window width (Material 3)', () {
    expect(sizeClassFor(360), SizeClass.compact);
    expect(sizeClassFor(599), SizeClass.compact);
    expect(sizeClassFor(600), SizeClass.medium);
    expect(sizeClassFor(839), SizeClass.medium);
    expect(sizeClassFor(840), SizeClass.expanded);
    expect(sizeClassFor(1920), SizeClass.expanded);
  });

  test('grid columns: more items on wider screens, never fewer than min', () {
    expect(gridColumns(328, itemWidth: 100, gap: 12, min: 3), 3);
    expect(gridColumns(1000, itemWidth: 100, gap: 12), 9);
    expect(gridColumns(50, itemWidth: 100), 1);
    expect(gridColumns(1000, itemWidth: 100, max: 4), 4);
  });

  test('centered padding', () {
    expect(centeredPadding(400, maxWidth: 600), EdgeInsets.zero);
    expect(centeredPadding(1000, maxWidth: 600).left, 200);
    final p = centeredPadding(1000, maxWidth: 600, base: const EdgeInsets.all(16));
    expect(p.left, 16 + 184);
    expect(p.top, 16);
  });

  testWidgets('MaxWidth (old name) still keeps the reading width', (t) async {
    await pumpAt(t, const Size(1366, 768), const MaxWidth(child: SizedBox(key: Key('c'), height: 10, width: double.infinity)));
    expect(t.getSize(find.byKey(const Key('c'))).width, KBreakpoints.readingMaxWidth);
  });

  testWidgets('ResponsivePage: phone untouched, laptop centred', (t) async {
    const body = SizedBox(key: Key('b'), height: 10, width: double.infinity);
    await pumpAt(t, const Size(412, 915), const ResponsivePage(child: body));
    expect(t.getSize(find.byKey(const Key('b'))).width, 412);
    expect(find.byType(MaxWidthBox), findsNothing);
    await pumpAt(t, const Size(1366, 768), const ResponsivePage(child: body));
    expect(t.getSize(find.byKey(const Key('b'))).width, KResponsive.form);
    expect(t.getTopLeft(find.byKey(const Key('b'))).dx, (1366 - KResponsive.form) / 2);
  });

  testWidgets('ResponsiveButtonWidth: full width on a phone, max 400 on a laptop', (t) async {
    Widget button() => ResponsiveButtonWidth(
      child: FilledButton(
        key: const Key('btn'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: () {},
        child: const Text('Go'),
      ),
    );
    await pumpAt(t, const Size(360, 640), button());
    expect(t.getSize(find.byKey(const Key('btn'))).width, 360);
    await pumpAt(t, const Size(1920, 1080), button());
    expect(t.getSize(find.byKey(const Key('btn'))).width, KResponsive.button);
  });

  testWidgets('PhoneFrame: phone-sized centre with a phone MediaQuery on a laptop', (t) async {
    Size? seen;
    final child = Builder(builder: (c) {
      seen = MediaQuery.sizeOf(c);
      return const SizedBox.expand();
    });
    await pumpAt(t, const Size(412, 915), PhoneFrame(child: child));
    expect(find.byKey(const ValueKey('phone-frame')), findsNothing);
    expect(seen, const Size(412, 915));
    await pumpAt(t, const Size(1366, 768), PhoneFrame(child: child));
    expect(find.byKey(const ValueKey('phone-frame')), findsOneWidget);
    expect(seen!.width, KResponsive.phone);
    expect(sizeClassFor(seen!.width), SizeClass.compact);
    // a phone in landscape: full height, no gap
    await pumpAt(t, const Size(844, 390), PhoneFrame(child: child));
    expect(seen, const Size(KResponsive.phone, 390));
  });

  testWidgets('showFSheet: a bottom sheet on a phone, a centred dialog on a laptop', (t) async {
    Future<void> open(Size size) async {
      await t.pumpWidget(const SizedBox()); // a fresh app (no sheet left open)
      await pumpAt(
        t,
        size,
        Builder(
          builder: (c) => TextButton(
            onPressed: () => showFSheet<void>(
              context: c,
              isScrollControlled: true,
              builder: (_) => const Column(mainAxisSize: MainAxisSize.min, children: [Text('sheet body')]),
            ),
            child: const Text('open'),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
    }

    await open(const Size(412, 915));
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const ValueKey('fsheet-dialog')), findsNothing);
    await open(const Size(1366, 768));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byKey(const ValueKey('fsheet-dialog')), findsOneWidget);
    expect(find.text('sheet body'), findsOneWidget);
    final card = find.ancestor(of: find.text('sheet body'), matching: find.byType(Material)).first;
    expect(t.getSize(card).width, KResponsive.sheet);
  });
}
