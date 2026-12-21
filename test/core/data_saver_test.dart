// Polish 8: data saver.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kampuslink/core/device/data_saver.dart';
import 'package:kampuslink/core/device/device_class.dart' show liteLookProvider;
import 'package:kampuslink/core/device/device_net.dart';
import 'package:kampuslink/core/l10n/locale_controller.dart' show sharedPrefsProvider;
import 'package:kampuslink/data/brain/brain_plan_data.dart';
import 'package:kampuslink/data/db/app_database.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    SavingData.forget();
  });

  ProviderContainer make({required bool lite}) => ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        liteLookProvider.overrideWithValue(lite),
      ]);

  test('default: on for lite phones, off elsewhere; the choice wins and is kept', () async {
    final lite = make(lite: true), normal = make(lite: false);
    addTearDown(lite.dispose);
    addTearDown(normal.dispose);
    expect(lite.read(dataSaverProvider), isTrue);
    expect(normal.read(dataSaverProvider), isFalse);
    await lite.read(dataSaverChoiceProvider.notifier).set(false);
    expect(lite.read(dataSaverProvider), isFalse);
    expect(prefs.getString(dataSaverKey), 'off');
  });

  test('saving data only when on AND on mobile data (or Android data saver)', () async {
    SavingData.read = () async => const DeviceNet(metered: true);
    expect(await SavingData.now(false), isFalse);
    expect(await SavingData.now(true), isTrue);
    SavingData.forget();
    SavingData.read = () async => const DeviceNet(metered: false);
    expect(await SavingData.now(true), isFalse);
    SavingData.forget();
    SavingData.read = () async => const DeviceNet(metered: false, dataSaver: true);
    expect(await SavingData.now(true), isTrue);
    SavingData.forget();
    SavingData.read = () => readDeviceNet();
  });

  test('brain files: daily normally, weekly while saving data', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    var day = 100, calls = 0;
    var saving = false;
    BrainCdn cdn() => BrainCdn(db,
        today: () => day,
        weekly: () async => saving,
        fetch: (_) async {
          calls++;
          return http.Response('{"a":1}', 200);
        });
    await cdn().json('v2/brain/x.json');
    expect(calls, 1);
    day = 101;
    saving = true;
    await cdn().json('v2/brain/x.json');
    expect(calls, 1); // 1 day old, saving: the stored copy
    day = 107;
    await cdn().json('v2/brain/x.json');
    expect(calls, 2); // 7 days: checked again
    day = 108;
    saving = false;
    await cdn().json('v2/brain/x.json');
    expect(calls, 3); // normal: daily
  });
}
