import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/profile/offers.dart';
import 'package:kampuslink/features/onboarding/fhemt_onboarding.dart';

BacStream _s(String code, {bool active = false}) =>
    BacStream(code: code, id: 1, name: code, active: active);

void main() {
  test('server codes are upper case (kl_bac_streams)', () {
    expect(serverStreamCode('se'), 'SE');
    expect(serverStreamCode('m'), 'M');
  });

  test('server codes SE/M open the matching tiles', () {
    expect(soonStreams([_s('SE', active: true), _s('M')]), {'m'});
    expect(
      soonStreams([_s('SE', active: true), _s('M', active: true)]),
      isEmpty,
    );
  });

  test('offline (no options): only SE is pickable', () {
    expect(soonStreams(null), {'m'});
  });
}
