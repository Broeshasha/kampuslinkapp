import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/app/home_live_signal.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';
import 'package:kampuslink/features/night_battle/nb_models.dart';
import 'package:kampuslink/features/night_battle/nb_repository.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:kampuslink/ui/fhemt/nav_bar.dart';
import 'package:kampuslink/ui/fhemt/theme.dart';

final _start = DateTime.utc(2026, 12, 5, 19, 30); // 20:30 Algiers

NbTonight _tonight({NbStatus status = NbStatus.game}) => NbTonight(
  status: status,
  game: NbGame(
    id: 'nb-2026-12-05-se',
    streams: const ['se'],
    subject: 'math',
    startsAt: _start,
    n: 15,
  ),
);

LiveSignalState _at(DateTime now, {bool flag = true, NbTonight? tonight}) {
  final c = ProviderContainer(
    overrides: [
      phase2FlagsProvider.overrideWithValue(Phase2Flags(nightBattle: flag)),
      nbTonightProvider.overrideWithValue(AsyncData(tonight ?? _tonight())),
      nbNowProvider.overrideWithValue(() => now),
    ],
  );
  addTearDown(c.dispose);
  return c.read(homeLiveSignalProvider);
}

void main() {
  test('dot on from the lobby (10 min before) until the game is over', () {
    final m = const Duration(minutes: 1);
    expect(_at(_start.subtract(m * 11)).kind, LiveSignalKind.none);
    expect(
      _at(_start.subtract(m * 10)).kind,
      LiveSignalKind.live,
    ); // lobby open
    expect(_at(_start.add(m * 5)).kind, LiveSignalKind.live); // playing
    expect(_at(_start.add(m * 29)).kind, LiveSignalKind.live);
    expect(_at(_start.add(m * 30)).kind, LiveSignalKind.none); // over: stops
  });

  test('only real games: switch off / no game tonight -> nothing', () {
    expect(_at(_start, flag: false).kind, LiveSignalKind.none);
    expect(
      _at(_start, tonight: const NbTonight(status: NbStatus.noGame)).kind,
      LiveSignalKind.none,
    );
    expect(
      _at(_start, tonight: _tonight(status: NbStatus.offline)).kind,
      LiveSignalKind.none,
    );
  });

  Future<void> pumpDot(WidgetTester tester, {required bool lite}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: FhemtTheme.dark(),
        home: FhemtLook(
          lite: lite,
          child: const Scaffold(
            body: Center(
              child: LiveSignal(
                state: LiveSignalState.live(),
                child: Icon(Icons.home_rounded),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('pulses normally; still in lite mode (no ticking)', (
    tester,
  ) async {
    await pumpDot(tester, lite: false);
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(const SizedBox());
    await pumpDot(tester, lite: true);
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
