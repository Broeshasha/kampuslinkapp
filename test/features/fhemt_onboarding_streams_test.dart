import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/data/brain/brain_plan_data.dart' show brainSubjectOf;
import 'package:kampuslink/data/profile/offers.dart';
import 'package:kampuslink/features/onboarding/fhemt_onboarding.dart';
import 'package:kampuslink/ui/fhemt/tokens.dart' show FSubject, subjectForModule;

BacStream _s(String code, {bool active = false}) =>
    BacStream(code: code, id: 1, name: code, active: active);

void main() {
  test('server codes are upper case (kl_bac_streams)', () {
    expect(serverStreamCode('se'), 'SE');
    expect(serverStreamCode('m'), 'M');
    expect(serverStreamCode('mtm'), 'MTM');
  });

  test('server codes SE/M/MTM open the matching tiles', () {
    expect(soonStreams([_s('SE', active: true), _s('M'), _s('MTM')]), {
      'm',
      'mtm',
    });
    expect(
      soonStreams([_s('SE', active: true), _s('M', active: true), _s('MTM')]),
      {'mtm'},
    );
    expect(
      soonStreams([
        _s('SE', active: true),
        _s('M', active: true),
        _s('MTM', active: true),
      ]),
      isEmpty,
    );
  });

  test('LP / LE are only "Notify me"; GE has a button once the server opens it', () {
    expect(otherStreamCodes, {'GE', 'LP', 'LE'});
    expect(geIsOpen(null), isFalse);
    expect(geIsOpen([_s('GE')]), isFalse);
    expect(geIsOpen([_s('LP', active: true)]), isFalse);
    expect(geIsOpen([_s('GE', active: true)]), isTrue);
    expect(serverStreamCode('ge'), 'GE');
  });

  test('TM and GE modules: colour of their subject, no brain files yet', () {
    expect(subjectForModule(3015), FSubject.maths);
    expect(subjectForModule(3023), FSubject.maths);
    expect(subjectForModule(3020), FSubject.philosophy);
    for (var id = 3015; id <= 3024; id++) {
      expect(brainSubjectOf(id), isNull);
    }
    expect(brainSubjectOf(3014), 'math');
  });

  test('offline (no options): only SE is pickable', () {
    expect(soonStreams(null), {'m', 'mtm'});
  });
}
