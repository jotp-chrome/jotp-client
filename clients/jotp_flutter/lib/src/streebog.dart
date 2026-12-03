// GOST R 34.11-2012 compatibility with the Chrome client.
// Adapted from the Streebog routine in node-gost-crypto. See licenses/NOTICE.
import 'dart:convert';
import 'dart:typed_data';

part 'streebog_constants.dart';

final _table = _makeTable();
final _rounds = _words(base64Decode(_roundBytes));

Uint32List _words(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  return Uint32List.fromList([
    for (var index = 0; index < bytes.length; index += 4)
      data.getUint32(index, Endian.little),
  ]);
}

Uint32List _makeTable() {
  final substitution = base64Decode(_piBytes);
  final basis = _words(base64Decode(_basisBytes));
  final table = Uint32List(8 * 256 * 2);
  for (var row = 0; row < 8; row++) {
    for (var value = 0; value < 256; value++) {
      final byte = substitution[value];
      var low = 0;
      var high = 0;
      for (var bit = 0; bit < 8; bit++) {
        if ((byte & (1 << bit)) != 0) {
          final offset = (row * 8 + bit) * 2;
          low ^= basis[offset];
          high ^= basis[offset + 1];
        }
      }
      final offset = (row * 256 + value) * 2;
      table[offset] = low;
      table[offset + 1] = high;
    }
  }
  return table;
}

void _xor(Uint32List target, Uint32List other) {
  for (var i = 0; i < 16; i++) {
    target[i] ^= other[i];
  }
}

void _add(Uint32List target, Uint32List other) {
  var carry = 0;
  for (var i = 0; i < 16; i++) {
    final sum = target[i] + other[i] + carry;
    target[i] = sum & 0xffffffff;
    carry = sum >>> 32;
  }
}

void _transform(Uint32List target, Uint32List other) {
  final input = Uint32List.fromList(target);
  _xor(input, other);
  for (var column = 0; column < 8; column++) {
    var low = 0;
    var high = 0;
    for (var row = 0; row < 8; row++) {
      final index = row * 8 + column;
      final byte = (input[index ~/ 4] >>> ((index % 4) * 8)) & 0xff;
      final offset = (row * 256 + byte) * 2;
      low ^= _table[offset];
      high ^= _table[offset + 1];
    }
    target[column * 2] = low;
    target[column * 2 + 1] = high;
  }
}

void _compress(Uint32List hash, Uint32List length, Uint32List block) {
  final key = Uint32List.fromList(hash);
  _transform(key, length);
  final state = Uint32List.fromList(key);
  _transform(state, block);
  for (var i = 0; i < 12; i++) {
    final round = Uint32List.sublistView(_rounds, i * 16, (i + 1) * 16);
    _transform(key, round);
    if (i == 11) {
      _xor(state, key);
    } else {
      _transform(state, key);
    }
  }
  _xor(hash, state);
  _xor(hash, block);
}

Uint8List _digest(Uint8List message, bool short) {
  final hash = Uint32List(16);
  if (short) hash.fillRange(0, 16, 0x01010101);
  final length = Uint32List(16);
  final sigma = Uint32List(16);
  final increment = Uint32List(16)..[0] = 512;
  var offset = 0;
  while (offset + 64 <= message.length) {
    final block = _words(Uint8List.sublistView(message, offset, offset + 64));
    _compress(hash, length, block);
    _add(length, increment);
    _add(sigma, block);
    offset += 64;
  }
  final remaining = message.length - offset;
  final tail = Uint8List(64)
    ..setRange(0, remaining, message, offset)
    ..[remaining] = 1;
  final block = _words(tail);
  _compress(hash, length, block);
  _add(length, Uint32List(16)..[0] = remaining * 8);
  _add(sigma, block);
  final zero = Uint32List(16);
  _compress(hash, zero, length);
  _compress(hash, zero, sigma);
  final output = ByteData(short ? 32 : 64);
  for (var i = 0; i < output.lengthInBytes ~/ 4; i++) {
    output.setUint32(i * 4, hash[i + (short ? 8 : 0)], Endian.little);
  }
  return output.buffer.asUint8List();
}

Uint8List streebogHmac(
  Uint8List key,
  Uint8List message, {
  required bool short,
}) {
  final normalized = key.length > 64 ? _digest(key, short) : key;
  final padded = Uint8List(64)..setRange(0, normalized.length, normalized);
  final inner = Uint8List(64 + message.length)
    ..setRange(0, 64, padded.map((byte) => byte ^ 0x36))
    ..setRange(64, 64 + message.length, message);
  final innerHash = _digest(inner, short);
  final outer = Uint8List(64 + innerHash.length)
    ..setRange(0, 64, padded.map((byte) => byte ^ 0x5c))
    ..setRange(64, 64 + innerHash.length, innerHash);
  return _digest(outer, short);
}
