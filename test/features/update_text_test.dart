import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kampuslink/l10n/app_localizations.dart';

/// Key migration step 4 (founder 9 Dec): the "please update" texts are calm, say Fhemt, no fear (users are minors).
void main() {
  for (final lang in ['ar', 'fr', 'en']) {
    test('update texts are calm and say Fhemt ($lang)', () {
      final l = lookupAppLocalizations(Locale(lang));
      final all = '${l.updateTitle} ${l.updateBody} ${l.updateAvailable}';
      expect(all.contains('KampusLink'), isFalse);
      expect(l.updateBody.contains(lang == 'ar' ? 'فهمت' : 'Fhemt'), isTrue);
      for (final scary in ['too old', 'safe', 'trop ancienne', 'protéger', 'قديم', 'لحماية']) {
        expect(all.contains(scary), isFalse, reason: scary);
      }
    });
  }
}
