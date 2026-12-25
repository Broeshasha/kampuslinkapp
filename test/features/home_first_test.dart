// Counter home_first (+22): one per tap on the first Home card, totals only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/god/app_seen.dart';
import 'package:kampuslink/ui/fhemt/home/v2/home_v2_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a tap counts once and the card still works; a scroll does not count', (t) async {
    var first = 0, card = 0;
    await t.pumpWidget(MaterialApp(
      home: ListView(children: [
        FirstCardTap(
          onTap: () => first++,
          child: SizedBox(height: 200, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => card++, child: const Text('card'))),
        ),
        const SizedBox(height: 3000),
      ]),
    ));
    await t.tap(find.text('card'));
    await t.pump();
    expect((first, card), (1, 1));
    await t.drag(find.text('card'), const Offset(0, -60));
    await t.pumpAndSettle();
    expect((first, card), (1, 1));
  });

  test('home_first is one of the known keys', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSeen.bump('home_first');
    await AppSeen.bump('home_first');
    await AppSeen.bump('something_else');
    expect(AppSeen.todayCounts(await SharedPreferences.getInstance()), {'home_first': 2});
  });
}
