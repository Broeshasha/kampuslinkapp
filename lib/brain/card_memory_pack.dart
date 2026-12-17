// Brain V1: packed card memory format v1 (brain_card_memory.mem, format = 1, base64, max 64 KB).
// Spec: docs/claude/BRAIN_V1_SPEC.md section 5. Same bytes as tools/brain/brain_core.py pack_cards.
//
// byte 0: version (1); varint: card count; then per card, ids ascending:
//   varint id delta (id - previous id, first from 0) | float32 LE stability | uint16 LE round(D x 1000)
//   | uint16 LE due day | uint16 LE last day | varint reps | varint lapses
import 'dart:convert';
import 'dart:typed_data';

import 'fsrs.dart';

const int cardPackVersion = 1;
const int maxPackedB64 = 65536;

void _varint(int n, BytesBuilder out) {
  if (n < 0) throw ArgumentError('varint must be >= 0');
  while (true) {
    final byte = n & 0x7F;
    n >>= 7;
    if (n != 0) {
      out.addByte(byte | 0x80);
    } else {
      out.addByte(byte);
      return;
    }
  }
}

int _u16(int x) => x.clamp(0, 0xFFFF);

String packCards(Iterable<FsrsCard> cards) {
  final items = cards.toList()..sort((a, b) => a.id.compareTo(b.id));
  final out = BytesBuilder()..addByte(cardPackVersion);
  _varint(items.length, out);
  final fixed = ByteData(10);
  var prev = 0;
  for (var k = 0; k < items.length; k++) {
    final c = items[k];
    if (c.id < 0 || (k > 0 && c.id == prev)) throw ArgumentError('negative or duplicate card id');
    _varint(c.id - prev, out);
    prev = c.id;
    fixed
      ..setFloat32(0, c.s, Endian.little)
      ..setUint16(4, _u16(roundHalfUp(c.d * 1000.0)), Endian.little)
      ..setUint16(6, _u16(c.due), Endian.little)
      ..setUint16(8, _u16(c.last), Endian.little);
    out.add(fixed.buffer.asUint8List());
    _varint(c.reps, out);
    _varint(c.lapses, out);
  }
  final text = base64.encode(out.takeBytes());
  if (text.length > maxPackedB64) throw StateError('packed card memory over 64 KB');
  return text;
}

List<FsrsCard> unpackCards(String text) {
  final buf = base64.decode(text);
  if (buf.isEmpty || buf[0] != cardPackVersion) throw const FormatException('unknown card memory format');
  final view = ByteData.sublistView(buf);
  var i = 1;
  int readVarint() {
    var n = 0, shift = 0;
    while (true) {
      final byte = buf[i++];
      n |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) return n;
      shift += 7;
    }
  }

  final count = readVarint();
  final cards = <FsrsCard>[];
  var prev = 0;
  for (var k = 0; k < count; k++) {
    prev += readVarint();
    final s = view.getFloat32(i, Endian.little);
    final d = view.getUint16(i + 4, Endian.little) / 1000.0;
    final due = view.getUint16(i + 6, Endian.little);
    final last = view.getUint16(i + 8, Endian.little);
    i += 10;
    final reps = readVarint();
    final lapses = readVarint();
    cards.add(FsrsCard(id: prev, s: s, d: d, due: due, last: last, reps: reps, lapses: lapses));
  }
  if (i != buf.length) throw const FormatException('trailing bytes in card memory');
  return cards;
}
