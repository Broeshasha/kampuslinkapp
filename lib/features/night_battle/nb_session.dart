import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../ui/fhemt/models.dart' show asMap;
import '../../ui/fhemt/events.dart' show P2Events;
import 'nb_events.dart';
import 'nb_models.dart';
import 'nb_repository.dart' show nbLiveBase;
import 'nb_socket.dart';
import '../../core/net/host_fallback.dart';

/// Where the live game is (driven by kl-live messages).
enum NbStage { connecting, lobby, round, question, reveal, ranks, ended, error }

/// Inside a question: read (no options yet), answer (timer), wait (reveal soon).
enum NbQPhase { read, answer, wait }

/// One live game on this phone: the WebSocket, the server clock, the state.
/// Never throws to the screen: a lost connection reconnects (the server sends
/// a snapshot), a fatal error becomes [error].
class NbSession extends ChangeNotifier {
  NbSession({
    required this.gameId,
    required this.connect,
    required this.token,
    required this.userId,
    required this.now,
    this.appVersion = '',
    this.subjectHint = '',
    this.stream = '',
    this.shared = false,
    this.onMyAnswer,
  });

  /// Brain V1: my answer to question [i] was revealed (right or not, my
  /// time). Fair game: the brain counts it with half weight.
  final void Function(int i, bool right, int? ms)? onMyAnswer;

  final String gameId;
  final NbConnect connect;
  final String? Function() token;
  final String? userId;
  final DateTime Function() now;
  final String appVersion;
  final String subjectHint;

  /// For the nb_joined event: the student's stream and the shared night.
  final String stream;
  final bool shared;

  NbStage stage = NbStage.connecting;

  /// The connection dropped; we are trying again (the game goes on).
  bool reconnecting = false;

  /// Server clock minus the phone's clock (ms).
  int offsetMs = 0;
  int? startsAt;
  int questionsTotal = 0;
  String subject = '';

  /// Real players waiting: only when the server sends it (>= 50).
  int? lobbyCount;
  String roundName = '';
  int roundMult = 1;
  NbQuestion? q;
  int? myChoice;
  bool serverLocked = false;
  int? myMs;
  NbReveal? reveal;
  NbMe? me;
  NbTop? top;
  NbEnd? end;

  /// auth, not_eligible, closed, replaced, no_game, server
  String? error;

  /// The game's figures by question index, from hello (ready before the
  /// question, also for a late joiner).
  final figs = <int, Map<String, dynamic>>{};

  /// Reactions from everyone (one emoji per item, already capped).
  final reactions = StreamController<String>.broadcast();

  NbSocket? _socket;
  StreamSubscription<String>? _sub;
  Timer? _retry;
  int _tries = 0;
  bool _closed = false;
  bool _joinedLogged = false;
  bool _endLogged = false;
  int _lastReactAt = 0;
  final _pings = <int>{};

  int get serverNow => now().millisecondsSinceEpoch + offsetMs;

  NbQPhase get qPhase {
    final x = q;
    if (x == null) return NbQPhase.wait;
    final t = serverNow;
    if (t < x.tOpen) return NbQPhase.read;
    if (t < x.tClose) return NbQPhase.answer;
    return NbQPhase.wait;
  }

  /// Seconds left to answer (rounded up).
  int get secondsLeft {
    final x = q;
    if (x == null) return 0;
    return ((x.tClose - serverNow) / 1000).ceil().clamp(0, x.ansMs ~/ 1000);
  }

  Duration get untilStart =>
      Duration(milliseconds: ((startsAt ?? serverNow) - serverNow).clamp(0, 1 << 40));

  Future<void> start() => _connect();

  /// App back in front: reconnect at once if the socket is gone.
  void resume() {
    if (_closed || stage == NbStage.error) return;
    if (_socket == null) {
      _retry?.cancel();
      _connect();
    }
  }

  Future<void> _connect() async {
    if (_closed) return;
    final uid = userId;
    final t = token();
    if (uid == null || t == null) {
      _fatal('auth');
      return;
    }
    // our domain first; after a failed connect the retry uses the other address
    final url = HostFallback.current(
      Uri.parse('$nbLiveBase/live/$gameId/ws'),
    ).replace(scheme: 'wss', queryParameters: {'u': uid});
    try {
      final s = await connect(url);
      if (_closed) {
        await s.close();
        return;
      }
      _socket = s;
      _sub = s.messages.listen(_onMessage, onDone: () => _onDone(s), onError: (_) {}, cancelOnError: false);
      _send({'t': 'join', 'token': t, 'app_version': appVersion});
      _ping();
    } catch (_) {
      HostFallback.failed(url.replace(scheme: 'https'));
      _scheduleRetry();
    }
  }

  void _ping() {
    final c = now().millisecondsSinceEpoch;
    _pings.add(c);
    _send({'t': 'ping', 'c': c});
  }

  void _onDone(NbSocket s) {
    if (!identical(s, _socket)) return;
    _socket = null;
    _sub = null;
    if (_closed || stage == NbStage.ended || stage == NbStage.error) return;
    if (s.closeCode == 4000) {
      _fatal('replaced');
      return;
    }
    if (s.closeCode == 4001) {
      _fatal('auth');
      return;
    }
    if (s.closeCode == 4003) {
      _fatal('not_eligible');
      return;
    }
    _scheduleRetry();
  }

  void _scheduleRetry([Duration? after]) {
    if (_closed) return;
    reconnecting = stage != NbStage.connecting;
    _tries++;
    final wait = after ?? Duration(seconds: [1, 2, 4, 8][(_tries - 1).clamp(0, 3)]);
    _retry?.cancel();
    _retry = Timer(wait, _connect);
    notifyListeners();
  }

  void _fatal(String code) {
    error = code;
    stage = NbStage.error;
    reconnecting = false;
    _retry?.cancel();
    notifyListeners();
  }

  void _send(Map<String, Object?> m) {
    try {
      _socket?.send(jsonEncode(m));
    } catch (_) {}
  }

  /// Handles one server message (public for tests).
  @visibleForTesting
  void handle(String raw) => _onMessage(raw);

  void _onMessage(String raw) {
    Map<String, dynamic> m;
    try {
      m = asMap(jsonDecode(raw));
    } catch (_) {
      return;
    }
    final local = now().millisecondsSinceEpoch;
    switch (m['t']) {
      case 'hello':
        if (m['clock'] is num) offsetMs = (m['clock'] as num).toInt() - local;
        startsAt = (m['starts'] as num?)?.toInt() ?? startsAt;
        questionsTotal = (m['n'] as num?)?.toInt() ?? questionsTotal;
        subject = '${m['subject'] ?? subjectHint}';
        for (final f in (m['figs'] as List?) ?? const []) {
          if (f is Map && f['i'] is int && f['fig'] is Map) figs[f['i'] as int] = asMap(f['fig']);
        }
        _tries = 0;
        reconnecting = false;
        if (stage == NbStage.connecting) stage = NbStage.lobby;
        if (!_joinedLogged) {
          _joinedLogged = true;
          P2Events.nbJoined(stream, shared);
        }
      case 'pong':
        final c = (m['c'] as num?)?.toInt();
        final s = (m['s'] as num?)?.toInt();
        if (c != null && s != null && _pings.remove(c)) {
          offsetMs = s - (c + (local - c) ~/ 2);
        }
        return;
      case 'sp':
        _send({'t': 'spr'});
        return;
      case 'lobby':
        lobbyCount = (m['n'] as num?)?.toInt();
        startsAt = (m['starts'] as num?)?.toInt() ?? startsAt;
        if (stage == NbStage.connecting || stage == NbStage.lobby) stage = NbStage.lobby;
      case 'round':
        roundName = '${m['name'] ?? ''}';
        roundMult = (m['mult'] as num?)?.toInt() ?? 1;
        stage = NbStage.round;
      case 'q':
        final raw = NbQuestion.fromJson(m);
        final nq = raw.withFig(figs[raw.i]);
        final same = q?.i == nq.i;
        final pending = same ? myChoice : null;
        q = nq;
        questionsTotal = nq.n;
        if (nq.round != roundName) {
          roundName = nq.round;
          roundMult = _mult(nq.round);
        }
        if (!same) {
          myChoice = nq.answered;
          myMs = null;
          serverLocked = nq.answered != null;
          reveal = null;
        } else if (nq.answered != null) {
          myChoice = nq.answered;
          serverLocked = true;
        } else if (pending != null && qPhase == NbQPhase.answer) {
          // answered while the connection was down: send it again
          _send({'t': 'ans', 'i': nq.i, 'c': pending});
        }
        stage = NbStage.question;
      case 'locked':
        if (m['i'] == q?.i) serverLocked = true;
      case 'reveal':
        final r = NbReveal.fromJson(m);
        final newReveal = reveal?.i != r.i;
        reveal = r;
        me = NbMe.fromJson(m['me']) ?? me;
        stage = NbStage.reveal;
        if (newReveal && m['snap'] == null) {
          NbEvents.answer(r.i, me?.ok ?? -1, myMs ?? -1);
          final mine = myChoice;
          if (mine != null) onMyAnswer?.call(r.i, mine == r.correct, myMs);
        }
      case 'top':
        top = NbTop.fromJson(m);
        stage = NbStage.ranks;
      case 'react':
        final counts = asMap(m['counts']);
        for (final e in counts.entries) {
          if (!nbReactions.contains(e.key)) continue;
          final n = e.value is num ? (e.value as num).toInt().clamp(0, 4) : 0;
          for (var k = 0; k < n; k++) {
            reactions.add(e.key);
          }
        }
        return;
      case 'end':
        end = NbEnd.fromJson(m);
        stage = NbStage.ended;
        final f = end!.me;
        if (!_endLogged && f != null) {
          _endLogged = true;
          NbEvents.gameEnd(f.rank, f.score);
        }
        _retry?.cancel();
      case 'err':
        final code = '${m['code'] ?? 'server'}';
        if (code == 'not_open') {
          // the lobby is not open yet (clock difference): try again soon
          _socket?.close();
          _scheduleRetry(const Duration(seconds: 15));
          return;
        }
        _fatal(code);
        return;
      default:
        return;
    }
    notifyListeners();
  }

  static int _mult(String round) => switch (round) {
    'final' => 2,
    'golden' => 3,
    _ => 1,
  };

  /// Tap on an option: locked at once, sent once.
  void answer(int c) {
    final x = q;
    if (x == null || myChoice != null || qPhase != NbQPhase.answer) return;
    myChoice = c;
    myMs = (serverNow - x.tOpen).clamp(0, x.ansMs);
    _send({'t': 'ans', 'i': x.i, 'c': c});
    notifyListeners();
  }

  /// One of the fixed reactions, at most one a second (the server drops more).
  bool react(String e) {
    final i = nbReactions.indexOf(e);
    final t = now().millisecondsSinceEpoch;
    if (i < 0 || t - _lastReactAt < 1000 || _socket == null) return false;
    _lastReactAt = t;
    _send({'t': 'react', 'e': e});
    NbEvents.reactionSent(i);
    return true;
  }

  /// Try again after a fatal error the student can fix (e.g. network).
  void retry() {
    _retry?.cancel(); // one connect at a time
    error = null;
    stage = NbStage.connecting;
    _tries = 0;
    notifyListeners();
    _connect();
  }

  @override
  void dispose() {
    _closed = true;
    _retry?.cancel();
    _sub?.cancel();
    _socket?.close();
    reactions.close();
    super.dispose();
  }
}
