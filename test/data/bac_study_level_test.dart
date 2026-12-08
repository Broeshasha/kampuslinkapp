import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/auth/auth_controller.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart';
import 'package:kampuslink/core/errors/result.dart';
import 'package:kampuslink/data/catalog/catalog.dart';
import 'package:kampuslink/data/profile/study_level.dart';
import 'package:kampuslink/data/providers.dart';
import 'package:kampuslink/data/remote/kampus_api.dart';
import 'package:kampuslink/data/sync/sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phone session 8 Dec: after the bac onboarding the app sent the
/// university call set_study_level -> 400 invalid_speciality. University is
/// frozen: a bac account never sends it.
class _Api implements KampusApi {
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> setStudyLevel(String year, int? sem) async {
    calls.add('set_study_level $year');
    return {'academic_year': year};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _syncCalls = <String>[];

class _Sync extends SyncController {
  @override
  Future<void> modulesChanged() async => _syncCalls.add('modulesChanged');

  @override
  Future<void> syncNow({bool force = false, bool auto = false}) async =>
      _syncCalls.add('syncNow');
}

Future<(ProviderContainer, _Api)> _container({
  required bool bac,
  Map<String, Object> prefsInit = const {},
}) async {
  _syncCalls.clear();
  SharedPreferences.setMockInitialValues(prefsInit);
  final prefs = await SharedPreferences.getInstance();
  final api = _Api();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      isSignedInProvider.overrideWithValue(true),
      kampusApiProvider.overrideWithValue(api),
      isBacProvider.overrideWithValue(bac),
      syncControllerProvider.overrideWith(_Sync.new),
    ],
  );
  addTearDown(container.dispose);
  return (container, api);
}

void main() {
  test('bac onboarding: year applied on the phone, nothing sent', () async {
    // right after set_bac_profile the catalog may not say bac yet
    final (c, api) = await _container(bac: false);
    final r = await c
        .read(studyLevelProvider.notifier)
        .save('3AS', null, bac: true);
    expect(r, isA<Ok<void>>());
    expect(api.calls, isEmpty);
    expect(c.read(studyLevelProvider).year, '3AS');
    expect(c.read(studyLevelProvider).pending, isFalse);
    // the stream changed the module list: fetch the new one
    expect(_syncCalls, ['modulesChanged']);
    expect(c.read(sharedPrefsProvider).getString('study_level_pending'), null);
  });

  test('bac account: a pending university level is dropped, not sent', () async {
    final (c, api) = await _container(
      bac: true,
      prefsInit: {
        'study_level_pending': jsonEncode({'year': 'L2', 'semester': 3}),
      },
    );
    final r = await c.read(studyLevelProvider.notifier).flushPending();
    expect(r, isA<Ok<void>>());
    expect(api.calls, isEmpty);
    expect(c.read(sharedPrefsProvider).getString('study_level_pending'), null);
  });

  test('bac account: save() never sends set_study_level', () async {
    final (c, api) = await _container(bac: true);
    await c.read(studyLevelProvider.notifier).save('3AS', null);
    expect(api.calls, isEmpty);
  });
}
