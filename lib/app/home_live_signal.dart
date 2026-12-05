import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/phase2_flags.dart';
import '../features/night_battle/nb_models.dart' show NbStatus;
import '../features/night_battle/nb_repository.dart'
    show nbNowProvider, nbTonightProvider;
import '../ui/fhemt/nav_bar.dart' show LiveSignalState;

/// Live dot on the Home tab: on from the lobby opening (10 min before) until
/// the game is over (start + 30 min). Only tonight's REAL game (switch
/// p2_night_battle + the day file); nothing otherwise.
LiveSignalState nbLiveSignal({
  required DateTime now,
  DateTime? lobbyOpens,
  DateTime? over,
}) {
  if (lobbyOpens == null || over == null) {
    return const LiveSignalState.none();
  }
  return !now.isBefore(lobbyOpens) && now.isBefore(over)
      ? const LiveSignalState.live()
      : const LiveSignalState.none();
}

/// Rebuilds itself exactly at the next change (lobby opens / game over):
/// no polling, no timer when there is no game.
class HomeLiveSignal extends Notifier<LiveSignalState> {
  Timer? _timer;

  @override
  LiveSignalState build() {
    ref.onDispose(() => _timer?.cancel());
    _timer?.cancel();
    if (!ref.watch(phase2FlagsProvider).nightBattle) {
      return const LiveSignalState.none();
    }
    final tonight = ref.watch(nbTonightProvider).value;
    final game = tonight?.status == NbStatus.game ? tonight?.game : null;
    if (game == null) return const LiveSignalState.none();
    final now = ref.watch(nbNowProvider)();
    final next = [
      game.lobbyOpens,
      game.over,
    ].where((t) => t.isAfter(now)).fold<DateTime?>(null, (a, b) => a ?? b);
    if (next != null) {
      _timer = Timer(
        next.difference(now) + const Duration(seconds: 1),
        ref.invalidateSelf,
      );
    }
    return nbLiveSignal(
      now: now,
      lobbyOpens: game.lobbyOpens,
      over: game.over,
    );
  }
}

final homeLiveSignalProvider =
    NotifierProvider<HomeLiveSignal, LiveSignalState>(HomeLiveSignal.new);
