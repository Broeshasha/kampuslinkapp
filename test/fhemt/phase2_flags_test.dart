import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/core/config/phase2_flags.dart';

void main() {
  const founder = '11111111-1111-1111-1111-111111111111';
  const student = '22222222-2222-2222-2222-222222222222';

  test('missing or false = off for everyone', () {
    expect(Phase2Flags.fromConfig(null, founder).newLook, isFalse);
    expect(
      Phase2Flags.fromConfig({'p2_new_look': false}, founder).newLook,
      isFalse,
    );
  });

  test('a list of user ids = on only for those accounts', () {
    final c = {
      'p2_new_look': [founder],
    };
    expect(Phase2Flags.fromConfig(c, founder).newLook, isTrue);
    expect(Phase2Flags.fromConfig(c, student).newLook, isFalse);
    expect(Phase2Flags.fromConfig(c, null).newLook, isFalse);
  });

  test('true = on for everyone; other keys stay off', () {
    final f = Phase2Flags.fromConfig({'p2_new_look': true}, student);
    expect(f.newLook, isTrue);
    expect(f.channels, isFalse);
  });

  test('strings never switch it on', () {
    expect(flagOn('true', founder), isFalse);
    expect(flagOn(founder, founder), isFalse);
  });
}
