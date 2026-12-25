// Lesson clips on a 2 GB phone: a test app, run ONLY by the GitHub workflow
// "Clips on a 2 GB phone" (tools/phone_test/clips_host.py drives it).
//
// A plain app and not the integration_test package: no test binding between
// the frames and the numbers, and nothing new in the real app's packages.
// The lesson page, clip view, player, file store and database are the app's
// own. Sample lessons, no account, no server of ours, no student data.
//
// The limits are the constants below; they were written before the first run.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show kProfileMode;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kampuslink/core/auth/auth_controller.dart' show isSignedInProvider;
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/device/device_class.dart';
import 'package:kampuslink/core/device/device_net.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/core/theme/app_theme.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/clips/clip_files.dart';
import 'package:kampuslink/data/clips/clip_providers.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart' show appDatabaseProvider;
import 'package:kampuslink/features/lesson/lesson_clip_view.dart';
import 'package:kampuslink/features/lesson/lesson_reader_page.dart';
import 'package:kampuslink/l10n/app_localizations.dart';
import 'package:kampuslink/ui/fhemt/look.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';

const _host = 'http://10.0.2.2:8099';

// ---------------------------------------------------------------- limits
/// With clips minus without clips, same lesson, same scroll.
const maxBuildP90DiffMs = 4.0;
const maxRasterP90DiffMs = 16.0;
const maxOver32DiffPoints = 10.0;

/// Memory (total PSS after a garbage collection), in MB.
const maxGrowth5to10Mb = 15.0;
const maxGrowth1to10Mb = 40.0;

const cacheCapBytes = 4 * 1024 * 1024;

// --------------------------------------------------------------- players
/// The real player, counted from its creation until dispose has finished.
class _Counted extends VideoPlayerController {
  _Counted(String path)
    : super.file(File(path), videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true)) {
    all.add(this);
    created++;
    most = math.max(most, all.length);
  }
  static final all = <_Counted>{};
  static int created = 0, most = 0, failed = 0;
  static int get playing => all.where((c) => c.value.isPlaying).length;
  bool _gone = false;

  @override
  Future<void> initialize() async {
    try {
      await super.initialize();
    } catch (_) {
      failed++;
      rethrow;
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await super.dispose();
    } finally {
      if (!_gone) all.remove(this);
      _gone = true;
    }
  }
}

// ------------------------------------------------------------------ host
final _http = HttpClient();

Future<List<int>> _get(String path) async {
  final q = await _http.getUrl(Uri.parse('$_host/$path'));
  final r = await q.close();
  final bytes = await r.fold<List<int>>([], (a, b) => a..addAll(b));
  if (r.statusCode != 200) throw HttpException('$path: ${r.statusCode}');
  return bytes;
}

Future<Map<String, dynamic>> _cmd(String c) async =>
    jsonDecode(utf8.decode(await _get('cmd/$c'))) as Map<String, dynamic>;

Future<void> _post(String path, Object body) async {
  final data = utf8.encode(jsonEncode(body));
  final q = await _http.postUrl(Uri.parse('$_host/$path'))
    ..contentLength = data.length;
  q.add(data);
  await (await q.close()).drain<void>();
}

var _videoBytes = 0, _posterBytes = 0, _videos = 0;

Future<Uint8List?> _fetch(String url, int max) async {
  final b = Uint8List.fromList(await _get('files/$url'));
  if (url.contains('.mp4')) {
    _videoBytes += b.length;
    _videos++;
  } else {
    _posterBytes += b.length;
  }
  return b.length <= max ? b : null;
}

// --------------------------------------------------------------- results
final _report = <String, Object?>{};
final _checks = <Map<String, Object?>>[];
final _errors = <String>[];

void _check(String name, bool ok, Object? got, String limit) =>
    _checks.add({'name': name, 'ok': ok, 'got': '$got', 'limit': limit});

Future<void> _sleep(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

Future<bool> _until(bool Function() ok, {int seconds = 15}) async {
  final w = Stopwatch()..start();
  while (!ok()) {
    if (w.elapsed.inSeconds >= seconds) return false;
    await _sleep(50);
  }
  return true;
}

// ---------------------------------------------------------------- the app
final _nav = GlobalKey<NavigatorState>();
final _wifi = ValueNotifier(true);

/// The placement file as the server would send it; the phone has none yet.
late final String _placementFile;
final _online = StreamController<bool>.broadcast();
var _clipsNow = true;

/// The switch, turned like the server would: by a provider the app watches.
class _Switch extends Notifier<bool> {
  @override
  bool build() => true;
  void set(bool on) => state = on;
}

final _switch = NotifierProvider<_Switch, bool>(_Switch.new);

void _turnClips(bool on) {
  _clipsNow = on;
  ProviderScope.containerOf(_nav.currentContext!, listen: false).read(_switch.notifier).set(on);
}
const _blocks = 36;
const _after = [3, 16, 29];

Map<String, dynamic> _lesson(int id) => {
  'id': id,
  'ref': 'v2/chapter_01/ep$id',
  'v1_id': null,
  'position': id,
  'state': 'v2',
  'unit': {
    'ref': 'chapter_${'${id - 900000}'.padLeft(2, '0')}',
    'number': id - 900000,
    'title': {'ar': 'الوحدة', 'en': 'Unit'},
  },
  'estimated_minutes': 5,
  'i18n': {
    'ar': {
      'title': 'درس تجريبي $id',
      'summary': 'درس تجريبي',
      'blocks': [
        for (var i = 0; i < _blocks; i++)
          switch (i % 6) {
            0 => {'id': 'b$i', 'type': 'heading', 'content': 'العنوان $i'},
            4 => {'id': 'b$i', 'type': 'equation', 'latex': r'n = \frac{m}{M} + \sqrt{x^2 + ' '$i' r'}'},
            _ => {
              'id': 'b$i',
              'type': i % 6 == 2 ? 'definition' : 'paragraph',
              'content': 'نص تجريبي رقم $i ${'هذه جملة طويلة لقياس سرعة العرض ' * 5} \\(v = \\frac{d}{t}\\) ${'وهذه جملة أخرى ' * 4}',
            },
          },
      ],
    },
  },
  'cards': <Object?>[],
  'questions': <Object?>[],
};

List<_ClipAt> _seen() {
  final out = <_ClipAt>[];
  void visit(Element e) {
    if (e.widget is LessonClipView) {
      final box = e.renderObject;
      if (box is RenderBox && box.hasSize) out.add(_ClipAt(e, box.localToGlobal(Offset.zero) & box.size));
      return;
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return out;
}

class _ClipAt {
  _ClipAt(this.element, this.rect);
  final Element element;
  final Rect rect;
}

/// The lesson's own scroll view: the longest vertical one.
ScrollPosition? _position() {
  ScrollPosition? best;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final p = (e.state as ScrollableState).position;
      if (p.hasContentDimensions && p.axis == Axis.vertical && p.maxScrollExtent > (best?.maxScrollExtent ?? 0)) best = p;
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return best;
}

Future<ScrollPosition> _openLesson(int n) async {
  unawaited(_nav.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => LessonReaderPage(moduleId: 3001, lessonId: 900000 + n))));
  final want = _clipsNow ? 3 : 0;
  // built to the end: the scroll length does not change any more
  if (!await _until(() => (_position()?.maxScrollExtent ?? 0) > 1000 && _seen().length == want)) {
    throw StateError('lesson $n did not open (${_seen().length} clips, ${_position()?.maxScrollExtent})');
  }
  await _sleep(1500);
  return _position()!;
}

Future<void> _closeLesson() async {
  _nav.currentState!.pop();
  await _sleep(1500);
}

Future<void> _showClip(ScrollPosition p, int i) async {
  final view = MediaQuery.sizeOf(_nav.currentContext!);
  final r = _seen()[i].rect;
  await p.animateTo((p.pixels + r.center.dy - view.height / 2).clamp(0, p.maxScrollExtent),
      duration: const Duration(milliseconds: 900), curve: Curves.easeInOut);
}

// ----------------------------------------------- no placement file yet
/// The switch was just turned on: the clips come into the lesson that is
/// already open (that the text does not jump: widget test).
Future<void> _partFirstLesson() async {
  unawaited(_nav.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => const LessonReaderPage(moduleId: 3001, lessonId: 900001))));
  final open = await _until(() => (_position()?.maxScrollExtent ?? 0) > 1000);
  final before = _seen().length;
  final came = await _until(() => _seen().length == 3);
  _check('no placement file yet: clips come into the open lesson', open && before == 0 && came, '$before, then ${_seen().length} clips',
      '0, then 3 without reopening');
  await _closeLesson();
  _online.add(false); // from here the saved file only
  await _sleep(300);
}

// ------------------------------------------------------------ the frames
List<FrameTiming>? _timings;

Map<String, Object?> _stats(List<FrameTiming> all) {
  double ms(Duration d) => d.inMicroseconds / 1000;
  Map<String, double> of(List<double> v) {
    v.sort();
    double at(double q) => v[((v.length - 1) * q).round()];
    double r(double x) => double.parse(x.toStringAsFixed(2));
    return {'avg': r(v.reduce((a, b) => a + b) / v.length), 'p90': r(at(.9)), 'p99': r(at(.99)), 'max': r(v.last)};
  }

  final worst = [for (final t in all) math.max(ms(t.buildDuration), ms(t.rasterDuration))];
  double share(double over) => double.parse((worst.where((x) => x > over).length * 100 / worst.length).toStringAsFixed(2));
  return {
    'frames': all.length,
    'build': of([for (final t in all) ms(t.buildDuration)]),
    'raster': of([for (final t in all) ms(t.rasterDuration)]),
    'over16': share(16),
    'over32': share(32),
  };
}

/// Down and up twice at a reading-fast speed (700 px/s), never standing
/// still: only then the frames with and without clips can be compared.
Future<List<FrameTiming>> _scroll(int n, {required bool clips}) async {
  _turnClips(clips);
  await _sleep(300);
  final p = await _openLesson(n);
  final got = _timings = <FrameTiming>[];
  final one = Duration(milliseconds: (p.maxScrollExtent / 700 * 1000).round());
  for (var i = 0; i < 2; i++) {
    await p.animateTo(p.maxScrollExtent, duration: one, curve: Curves.linear);
    await p.animateTo(0, duration: one, curve: Curves.linear);
  }
  await _sleep(1200); // timings arrive up to a second late
  _timings = null;
  await _closeLesson();
  return got;
}

Future<void> _partFrames() async {
  await _scroll(1, clips: true); // warm-up, thrown away: shaders, first downloads, first codec
  final off = <FrameTiming>[], on = <FrameTiming>[];
  final before = _Counted.created;
  // off on on off: a phone that gets slower or faster with time does not
  // help one side
  off.addAll(await _scroll(1, clips: false));
  on.addAll(await _scroll(1, clips: true));
  on.addAll(await _scroll(1, clips: true));
  off.addAll(await _scroll(1, clips: false));
  final a = _stats(off), b = _stats(on);
  _report['frames'] = {'without': a, 'with': b, 'players_opened': _Counted.created - before};
  double d(String part, String q) => ((b[part]! as Map)[q] as double) - ((a[part]! as Map)[q] as double);
  _check('clips really played while scrolling', _Counted.created - before >= 6, _Counted.created - before, '>= 6 players opened');
  _check('build time p90, with minus without', d('build', 'p90') <= maxBuildP90DiffMs, '${d('build', 'p90').toStringAsFixed(2)} ms',
      '<= $maxBuildP90DiffMs ms');
  _check('raster time p90, with minus without', d('raster', 'p90') <= maxRasterP90DiffMs,
      '${d('raster', 'p90').toStringAsFixed(2)} ms', '<= $maxRasterP90DiffMs ms');
  final over = (b['over32']! as double) - (a['over32']! as double);
  _check('frames over 32 ms, with minus without', over <= maxOver32DiffPoints, '${over.toStringAsFixed(2)} points',
      '<= $maxOver32DiffPoints points');
}

// ----------------------------------------------------------- the players
Future<void> _partPlayers() async {
  _turnClips(true);
  await _sleep(300);
  final p = await _openLesson(2);
  final played = <bool>[];
  for (var i = 0; i < 3; i++) {
    await _showClip(p, i);
    played.add(await _until(() => _Counted.playing == 1));
  }
  _check('Wi-Fi: each of the 3 clips plays by itself', played.every((x) => x), played, 'all 3');
  final moving = _Counted.all.firstOrNull;
  final at = await moving?.position;
  await _sleep(1500);
  final later = await moving?.position;
  _check('the video really moves', at != null && later != null && at != later, '$at -> $later', 'another position after 1.5 s');

  // Home button and back, pressed by the host
  final states = <String>[];
  final life = AppLifecycleListener(onStateChange: (s) => states.add(s.name));
  await _cmd('background');
  final hidden = await _until(() => states.contains('paused'), seconds: 10);
  await _sleep(1500);
  final playing = _Counted.playing, alive = _Counted.all.length;
  _check('app in the background: nothing plays', hidden && playing == 0, 'background $hidden, playing $playing, alive $alive', '0 playing');
  final back = await _until(() => states.lastOrNull == 'resumed', seconds: 30);
  final again = await _until(() => _Counted.playing == 1);
  _check('back in the app: it plays again', back && again, 'resumed $back, playing ${_Counted.playing}', '1 playing');
  life.dispose();

  await _closeLesson();
  final none = await _until(() => _Counted.all.isEmpty, seconds: 5);
  _check('no player after leaving the lesson', none, _Counted.all.length, '0');
}

// ------------------------------------------------------------ the memory
Future<bool> _dartGc() async {
  try {
    final uri = (await developer.Service.getInfo()).serverUri;
    if (uri == null) return false;
    final ws = await WebSocket.connect(uri.replace(scheme: 'ws', path: '${uri.path}ws').toString());
    final answers = StreamIterator<dynamic>(ws);
    Future<Map<String, dynamic>> call(String m, [Map<String, Object?> p = const {}]) async {
      ws.add(jsonEncode({'jsonrpc': '2.0', 'id': m, 'method': m, 'params': p}));
      while (await answers.moveNext()) {
        final j = jsonDecode('${answers.current}') as Map<String, dynamic>;
        if (j['id'] == m) return j;
      }
      return {};
    }

    var ok = false;
    final vm = await call('getVM');
    for (final i in ((vm['result'] as Map?)?['isolates'] as List?) ?? const []) {
      final r = await call('getAllocationProfile', {'isolateId': (i as Map)['id'], 'gc': true});
      ok = r['result'] != null;
    }
    await ws.close();
    return ok;
  } catch (e) {
    _report['dart_gc_error'] = '$e';
    return false;
  }
}

Future<Map<String, dynamic>> _memory(String label) async {
  final raw = await _cmd('mem');
  final gc = await _dartGc();
  final java = await _cmd('javagc');
  await _sleep(3000);
  final clean = await _cmd('mem');
  final cache = PaintingBinding.instance.imageCache;
  return {
    'label': label,
    'pss_mb': raw['total_mb'],
    'after_gc_mb': clean['total_mb'],
    'after_gc': clean,
    'dart_gc': gc,
    'java_gc': java['ok'],
    'image_cache_mb': double.parse((cache.currentSizeBytes / (1 << 20)).toStringAsFixed(1)),
    'image_cache_live': cache.liveImageCount,
    'players': _Counted.all.length,
  };
}

Future<List<Map<String, dynamic>>> _tenLessons({required bool clips}) async {
  _turnClips(clips);
  await _sleep(300);
  final out = <Map<String, dynamic>>[];
  for (var n = 1; n <= 10; n++) {
    final p = await _openLesson(n);
    for (var i = 0; i < 3; i++) {
      if (clips) {
        await _showClip(p, i);
        await _until(() => _Counted.playing == 1, seconds: 8);
        await _sleep(1500);
      } else {
        await p.animateTo(p.maxScrollExtent * (i + 1) / 3, duration: const Duration(milliseconds: 900), curve: Curves.easeInOut);
        await _sleep(1500);
      }
    }
    await _closeLesson();
    if (n == 1 || n == 5 || n == 10) out.add(await _memory('after lesson $n'));
  }
  return out;
}

Future<void> _partMemory() async {
  final idle = await _memory('before');
  final openedBefore = _Counted.created;
  final on = await _tenLessons(clips: true);
  final opened = _Counted.created - openedBefore;
  final size = await _files.sizeBytes();
  final off = await _tenLessons(clips: false);
  _report['memory'] = {'before': idle, 'with': on, 'then_without': off, 'players_opened': opened};
  double at(List<Map<String, dynamic>> l, int i) => (l[i]['after_gc_mb'] as num).toDouble();
  _check('10 lessons x 3 clips were really played', opened >= 30, opened, '>= 30 players opened');
  _check('garbage collection before each measure', [idle, ...on, ...off].every((m) => m['dart_gc'] == true && m['java_gc'] == true),
      'Dart ${idle['dart_gc']}, Java ${idle['java_gc']}', 'both');
  _check('memory, lesson 5 to lesson 10 (after GC)', at(on, 2) - at(on, 1) <= maxGrowth5to10Mb,
      '${(at(on, 2) - at(on, 1)).toStringAsFixed(1)} MB', '<= $maxGrowth5to10Mb MB');
  _check('memory, lesson 1 to lesson 10 (after GC)', at(on, 2) - at(on, 0) <= maxGrowth1to10Mb,
      '${(at(on, 2) - at(on, 0)).toStringAsFixed(1)} MB', '<= $maxGrowth1to10Mb MB');
  _report['cache'] = {'cap': cacheCapBytes, 'size': size, 'videos_downloaded': _videos, 'video_bytes': _videoBytes};
  _check('saved clips stay under the cap', size <= cacheCapBytes && _videoBytes > cacheCapBytes,
      '$size bytes kept of $_videoBytes downloaded', '<= $cacheCapBytes, with more than that downloaded');
}

// ------------------------------------------------------------ mobile data
Future<void> _partMobileData() async {
  await _files.clear();
  _wifi.value = false;
  _turnClips(true);
  await _sleep(300);
  _videoBytes = _posterBytes = _videos = 0;
  final opened = _Counted.created;
  final p = await _openLesson(3);
  for (var i = 0; i < 3; i++) {
    await _showClip(p, i);
    await _sleep(2000);
  }
  final v = _videoBytes, b = _posterBytes;
  _check('mobile data: posters only', v == 0 && b > 0 && _Counted.created == opened, 'posters $b bytes, video $v bytes', '0 video bytes, no player');
  final c = _seen()[2].rect.center * MediaQuery.devicePixelRatioOf(_nav.currentContext!);
  await _cmd('tap?x=${c.dx.round()}&y=${c.dy.round()}'); // a real touch
  final plays = await _until(() => _Counted.playing == 1);
  _check('mobile data: a tap plays that one clip', plays && _videos == 1, 'playing $plays, $_videos video, $_videoBytes bytes', '1 video');
  _report['mobile_data'] = {'poster_bytes': b, 'video_bytes_before_tap': v, 'video_bytes_after_tap': _videoBytes};
  await _closeLesson();
  _wifi.value = true;
}

late final ClipFiles _files;

Future<void> _run() async {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  _report['phone'] = {
    ...await _cmd('phone'),
    'profile_build': kProfileMode,
    'screen': '${view.physicalSize.width.round()}x${view.physicalSize.height.round()} @${view.devicePixelRatio}',
    'image_cache_limit_mb': PaintingBinding.instance.imageCache.maximumSizeBytes >> 20,
    'metered_as_android_says': (await readDeviceNet()).metered,
  };
  for (final (name, part) in [
    ('first lesson', _partFirstLesson),
    ('frames', _partFrames),
    ('players', _partPlayers),
    ('memory', _partMemory),
    ('mobile data', _partMobileData),
  ]) {
    await _post('log', {'part': name});
    try {
      await part();
    } catch (e, s) {
      _check('part "$name" ran to its end', false, '$e ${'$s'.split('\n').take(4).join(' | ')}', 'no error');
      _nav.currentState!.popUntil((r) => r.isFirst);
      _wifi.value = true;
      await _sleep(1500);
    }
    // a later crash does not lose these numbers
    await _post('partial', {'report': _report, 'checks': _checks});
  }
  _check('never more than one player alive, all parts', _Counted.most == 1, _Counted.most, '1');
  _check('the phone could open every clip', _Counted.failed == 0, '${_Counted.failed} failed of ${_Counted.created}', '0 failed');
  _check('no Flutter error on screen', _errors.isEmpty, _errors.toSet().take(5).toList(), 'none');
  await _post('done', {'report': _report, 'checks': _checks});
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  FlutterError.onError = (d) {
    _errors.add('${d.exception}'.split('\n').first);
    FlutterError.presentError(d);
  };
  SchedulerBinding.instance.addTimingsCallback((t) => _timings?.addAll(t));
  try {
    final dir = await Directory.systemTemp.createTemp('clips');
    _files = ClipFiles(fetch: _fetch, folder: () async => dir, cap: cacheCapBytes);
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase(NativeDatabase.memory());
    final clips = jsonDecode(utf8.decode(await _get('clips.json'))) as Map<String, dynamic>;
    final ids = clips.keys.toList();
    if (ids.length != 30) throw StateError('30 sample clips expected, got ${ids.length}');
    for (var n = 1; n <= 10; n++) {
      await BundleImporter(db).importLesson(-3001, _lesson(900000 + n));
    }
    _placementFile = jsonEncode({
      'v': 1,
      'min_build': 1, // this test app has the last version's number
      'clips': clips,
      'places': [
        for (var n = 1; n <= 10; n++)
          for (var i = 0; i < 3; i++)
            {
              'clip': ids[(n - 1) * 3 + i],
              'module': 3001,
              'chapter': 'chapter_${'$n'.padLeft(2, '0')}',
              'after': 'b${_after[i]}',
              'in': ['v2'],
            },
      ],
    });
    runApp(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        isSignedInProvider.overrideWithValue(true),
        connectivityProvider.overrideWith((ref) => _online.stream),
        // never the live file: the sample lessons are not in it (runs
        // 51837941015 and 51839559958)
        clipPlacementsFetchProvider.overrideWithValue(() async {
          await _sleep(2500);
          return _placementFile;
        }),
        lessonClipsOnProvider.overrideWith((ref) => ref.watch(_switch)),
        clipFilesProvider.overrideWithValue(_files),
        clipAutoDataProvider.overrideWithValue(() async => _wifi.value),
        clipControllerFactoryProvider.overrideWithValue(_Counted.new),
      ],
      child: Consumer(
        builder: (context, ref, _) => FhemtDeviceLite(
          lite: ref.watch(liteLookProvider),
          child: MaterialApp(
            navigatorKey: _nav,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const Scaffold(body: Center(child: Text('clips test'))),
          ),
        ),
      ),
    ));
    await _sleep(1500);
    // the app's own cheap-phone detection (lite look, small picture cache)
    final container = ProviderScope.containerOf(_nav.currentContext!, listen: false);
    await container.read(deviceLowEndProvider.notifier).detect();
    _report['low_end_detected'] = container.read(deviceLowEndProvider);
    await _sleep(500);
    await _run();
  } catch (e, s) {
    debugPrint('clips test: $e\n$s');
    _check('the test app started', false, '$e ${'$s'.split('\n').take(5).join(' | ')}', 'no error');
    await _post('done', {'report': _report, 'checks': _checks});
  }
}
