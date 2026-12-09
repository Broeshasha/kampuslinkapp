import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../core/auth/auth_controller.dart';
import '../../core/config/app_config.dart' show packageInfoProvider;
import '../../core/config/founder.dart';
import '../../core/connectivity/connectivity.dart';
import '../../core/diag/frame_stats.dart';
import '../../core/diag/net_log.dart';
import '../../core/l10n/locale_controller.dart' show sharedPrefsProvider;
import '../../core/logging/logger.dart';
import '../../data/push/push_registration.dart' show pushTokenSavedFor;
import '../../data/reminders/exact_reminders.dart' show nbAlarmsProvider;
import '../../data/reminders/phone_power.dart';
import '../reminders/remind_doctor.dart' show remindDiagnostics;

/// Warnings / errors / fatals of this run, newest first, at most [max].
List<String> problemLines(List<String> recent, {int max = 50}) {
  final out = <String>[];
  for (final l in recent.reversed) {
    final parts = l.split(' ');
    if (parts.length > 1 && (parts[1] == 'W' || parts[1] == 'E' || parts[1] == 'F')) {
      out.add(l);
      if (out.length >= max) break;
    }
  }
  return out;
}

/// The whole report as one text (Copy report). No secrets: no token, no
/// user id, no query strings (NetLog keeps host + path only).
String founderReport({
  required String version,
  required String online,
  required String probes,
  required String tokenSaved,
  required List<String> phone,
  required List<String> problems,
  required List<NetCall> calls,
  List<String> homeFrames = const [],
  List<String> swipeFrames = const [],
}) {
  final b = StringBuffer()
    ..writeln('Fhemt diagnostics ${DateTime.now().toIso8601String()}')
    ..writeln('App: $version')
    ..writeln('Online: $online')
    ..writeln('Our servers: $probes')
    ..writeln('Push token saved: $tokenSaved')
    ..writeln()
    ..writeln('== Home scroll frames (this run, last 5 scrolls) ==')
    ..writeln(
      homeFrames.isEmpty
          ? 'none yet: scroll Home, then come back and refresh'
          : homeFrames.join('\n'),
    )
    ..writeln()
    ..writeln('== Card swipes (this run, last 5 swipes) ==')
    ..writeln(
      swipeFrames.isEmpty
          ? 'none yet: swipe Reels / flash cards / episode cards, then '
                'come back and refresh'
          : swipeFrames.join('\n'),
    )
    ..writeln()
    ..writeln('== Phone ==');
  for (final l in phone) {
    b.writeln(l);
  }
  b
    ..writeln()
    ..writeln('== Last ${problems.length} errors / warnings (newest first) ==');
  for (final l in problems) {
    b.writeln(l);
  }
  b
    ..writeln()
    ..writeln('== Last ${calls.length} network calls (newest first) ==');
  for (final c in calls.reversed) {
    b.writeln(c);
  }
  return b.toString();
}

/// Hidden founder diagnostics (STATE Next 1): founder account (or debug
/// builds) only, opened from Me > settings. Students never reach it: the
/// page itself also checks.
class FounderDiagPage extends ConsumerStatefulWidget {
  const FounderDiagPage({super.key});

  @override
  ConsumerState<FounderDiagPage> createState() => _FounderDiagState();
}

class _FounderDiagState extends ConsumerState<FounderDiagPage> {
  List<String> _phone = const [];
  String _probes = 'not checked yet';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    setState(() => _busy = true);
    final prefs = ref.read(sharedPrefsProvider);
    final power = ref.read(phonePowerProvider);
    final alarms = ref.read(nbAlarmsProvider);
    final probes = _checkHosts();
    final phone = await remindDiagnostics(
      prefs: prefs,
      power: power,
      alarms: alarms,
    );
    final p = await probes;
    if (!mounted) return;
    setState(() {
      _phone = phone;
      _probes = p;
      _busy = false;
    });
  }

  /// Each of our own hosts (the same list as the online check): status or error.
  Future<String> _checkHosts() async {
    final out = <String>[];
    for (final u in onlineProbeUrls()) {
      final sw = Stopwatch()..start();
      try {
        final r = await http.head(u).timeout(const Duration(seconds: 6));
        out.add('${u.host} ${r.statusCode} (${sw.elapsedMilliseconds}ms)');
      } catch (e) {
        out.add('${u.host} FAIL ${e.runtimeType} (${sw.elapsedMilliseconds}ms)');
      }
    }
    return out.isEmpty ? 'none configured' : out.join('; ');
  }

  String _report() {
    final info = ref.read(packageInfoProvider).value;
    return founderReport(
      version: info == null ? '?' : '${info.version}+${info.buildNumber}',
      online: ref.read(isOnlineProvider) ? 'yes' : 'NO',
      probes: _probes,
      tokenSaved: pushTokenSavedFor(
        ref.read(sharedPrefsProvider),
        ref.read(authControllerProvider).userId,
      ),
      phone: _phone,
      problems: problemLines(appLog.recent),
      calls: netLog.calls,
      homeFrames: [for (final f in HomeScrollFrames.history) f.line()],
      swipeFrames: SwipeFrames.lines(),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(founderToolsProvider)) {
      return const Scaffold(body: SizedBox.shrink());
    }
    ref.watch(packageInfoProvider);
    ref.watch(isOnlineProvider);
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      fontSize: 11,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Diagnostics (founder)'),
        actions: [
          IconButton(
            key: const Key('diag-refresh'),
            tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('diag-copy'),
            tooltip: 'Copy report',
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _report()));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Report copied')),
                );
              }
            },
            icon: const Icon(Icons.copy_rounded),
          ),
        ],
      ),
      body: ValueListenableBuilder<int>(
        valueListenable: netLog.changes,
        builder: (context, _, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (_busy) const LinearProgressIndicator(),
              SelectableText(_report(), style: mono),
            ],
          ),
        ),
      ),
    );
  }
}
