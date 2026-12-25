/// Content review (bac maths): the correct answer is first in 93 % of the
/// questions. The phone shows the options in a shuffled order that is
/// STABLE per question and per student (same order every time), and every
/// answer is still recorded with the ORIGINAL index (server, outbox, saved
/// quiz state never see the display order).
///
/// Returns display slot -> original index. True/false pairs and
/// options that are only labels keep their order ([keepsNaturalOrder]; when
/// [options] is not given, every pair does).
List<int> optionOrder(int questionId, String seed, int count, {List<String>? options}) {
  final order = List<int>.generate(count, (i) => i);
  if (count < 2 || (options == null ? count < 3 : keepsNaturalOrder(options))) return order;
  // Park-Miller: every product stays below 2^53 (same result on web).
  var x = 7;
  for (final c in '$seed:$questionId'.codeUnits) {
    x = (x * 31 + c) % 2147483647;
  }
  // neighbours (question 3001, 3002...) must not get look-alike orders
  for (var k = 0; k < 3; k++) {
    x = ((x ^ (x >> 13)) * 48271 + 11) % 2147483647;
  }
  if (x == 0) x = 1;
  for (var i = count - 1; i > 0; i--) {
    x = (x * 48271) % 2147483647;
    final j = x % (i + 1);
    final t = order[i];
    order[i] = order[j];
    order[j] = t;
  }
  return order;
}

const _labelSets = [
  {'a', 'b', 'c', 'd', 'e', 'f'},
  {'أ', 'ا', 'ب', 'ج', 'د', 'ه', 'هـ', 'و'},
  {'i', 'ii', 'iii', 'iv', 'v', 'vi'},
];

const _pairs = [
  {'صحيح', 'خطأ'},
  {'صح', 'خطأ'},
  {'صواب', 'خطأ'},
  {'صحيحة', 'خاطئة'},
  {'صحيح', 'خاطئ'},
  {'نعم', 'لا'},
  {'vrai', 'faux'},
  {'oui', 'non'},
  {'true', 'false'},
  {'yes', 'no'},
];

/// Options that read wrongly in another order: a true / false pair, or
/// options that are only labels (A, B, C / أ، ب، ج / I, II, III) naming the
/// parts of a figure. Every shuffle in the app asks this first.
bool keepsNaturalOrder(List<String> options) {
  if (options.length < 2) return true;
  final t = {
    for (final o in options) o.toLowerCase().replaceAll(RegExp(r'[\s().\[\]:$،-]'), ''),
  };
  if (t.length != options.length) return false;
  if (t.length == 2 && _pairs.any((p) => p.containsAll(t))) return true;
  return _labelSets.any((s) => s.containsAll(t));
}
