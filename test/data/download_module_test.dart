import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/connectivity/connectivity.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/data/bundle/bundle_importer.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/content/content_providers.dart';
import 'package:kampuslink/data/content/content_source.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:kampuslink/data/sync/download_failure.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends Fake implements KampusApi {
  @override
  Future<Map<String, dynamic>> getModuleBundle(
    int moduleId,
    List<String> langs,
  ) async => throw UnimplementedError();
}

/// Stores nothing: these tests look at the download's states only.
class _Importer extends BundleImporter {
  _Importer(super.db);
  final lessons = <int>[];

  @override
  Future<void> importLesson(
    int moduleId,
    Map<String, dynamic> lesson, {
    bool merge = false,
  }) async => lessons.add(lesson['id'] as int);

  @override
  Future<void> importExtras(int moduleId, Map<String, dynamic> extras) async {}

  @override
  Future<void> deleteLessons(Iterable<int> lessonIds) async {}
}

/// C11 (founder 6 Dec): «Download» on a module page did nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    await db
        .into(db.modules)
        .insert(
          ModulesCompanion.insert(
            id: const Value(7),
            name: 'Chimie',
            serverVersion: const Value(2),
            semester: const Value(2), // NOT the current semester
          ),
        );
  });
  tearDown(() => db.close());

  ProviderContainer make({
    bool online = true,
    bool signedIn = true,
    Completer<void>? lessonGate,
    bool lessonFails = false,
    List<Uri>? cdnUrls,
  }) {
    final importer = _Importer(db);
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        bundleImporterProvider.overrideWithValue(importer),
        kampusApiProvider.overrideWithValue(_Api()),
        catalogValueProvider.overrideWithValue(null),
        isSignedInProvider.overrideWithValue(signedIn),
        connectivityProvider.overrideWith((ref) => Stream.value(online)),
        contentSourceProvider.overrideWithValue(
          ContentSource(
            remoteManifest: (id, langs) async => {
              'version': 2,
              'extras_rev': 'x',
              'lessons': [
                {'id': 71, 'rev': 'a', 'position': 1},
                {'id': 72, 'rev': 'a', 'position': 2},
              ],
            },
            remoteLesson: (id, langs) async {
              await lessonGate?.future;
              if (lessonFails) throw TimeoutException('slow');
              return {'id': id};
            },
            remoteExtras: (id, langs) async => const {},
            remotePractice: (m, ch, langs) async => const [],
            remotePaper: (id, langs) async => const {},
            cdnGet: (url) async {
              cdnUrls?.add(url);
              throw const CdnError('none');
            },
            cdnPath: (_) => null,
            breaker: CdnBreaker(read: () => null, write: (_) {}),
          ),
        ),
      ],
    );
    c.listen(isOnlineProvider, (_, _) {});
    addTearDown(c.dispose);
    return c;
  }

  test('downloads THAT module now: busy at once, then done, no failure '
      '(even outside the current semester)', () async {
    final gate = Completer<void>();
    final c = make(lessonGate: gate);
    await c.read(connectivityProvider.future);
    final sync = c.read(syncControllerProvider.notifier);
    final run = sync.downloadModule(7);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(syncControllerProvider).downloading, contains(7));
    gate.complete();
    await run;
    final s = c.read(syncControllerProvider);
    expect(s.downloading, isNot(contains(7)));
    expect(s.failures[7], isNull);
    expect(s.progress[7], (done: 2, total: 2));
    final row = await (db.select(
      db.modules,
    )..where((t) => t.id.equals(7))).getSingle();
    expect(row.localVersion, 2);
  });

  test('a failing download shows a clear error (Retry), never silent', () async {
    final c = make(lessonFails: true);
    await c.read(connectivityProvider.future);
    // no 1 s / 4 s / 10 s waits in a test: the timeout is a transient error,
    // the downloader retries; we only check the end state
    await c.read(syncControllerProvider.notifier).downloadModule(7);
    final f = c.read(syncControllerProvider).failures[7];
    expect(f, isNotNull);
    expect(f!.kind, DownloadErrorKind.timeout);
    expect(c.read(syncControllerProvider).downloading, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('offline: an "offline" error at once, nothing hangs', () async {
    final c = make(online: false);
    await c.read(connectivityProvider.future);
    await c.read(syncControllerProvider.notifier).downloadModule(7);
    expect(
      c.read(syncControllerProvider).failures[7]?.kind,
      DownloadErrorKind.offline,
    );
  });

  test('not signed in: a clear error, not silence', () async {
    final c = make(signedIn: false);
    await c.read(connectivityProvider.future);
    await c.read(syncControllerProvider.notifier).downloadModule(7);
    expect(c.read(syncControllerProvider).failures[7], isNotNull);
  });

  test('a running whole-plan pass does not swallow the tap', () async {
    final c = make();
    await c.read(connectivityProvider.future);
    // a pass is running (the old button only set _pendingForce then)
    c.read(syncControllerProvider.notifier).state = c
        .read(syncControllerProvider)
        .copyWith(running: true);
    await c.read(syncControllerProvider.notifier).downloadModule(7);
    expect(c.read(syncControllerProvider).failures[7], isNull);
    expect(c.read(syncControllerProvider).progress[7], (done: 2, total: 2));
  });

  test('content comes only from our CDN host (files.kampus-link.com)', () {
    expect(Uri.parse(cdnBaseUrl).host, 'files.kampus-link.com');
  });
}
