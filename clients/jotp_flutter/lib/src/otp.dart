import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'models.dart';
import 'streebog.dart';

const _base32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const _steamAlphabet = '23456789BCDFGHJKMNPQRTVWXY';
final _base32Format = RegExp(r'^[A-Z2-7]+=*$');
final _hexFormat = RegExp(r'^[0-9a-fA-F]+$');

Uint8List _decodeSecret(String input, bool hexadecimal) {
  final secret = input.replaceAll(RegExp(r'\s'), '');
  String hex;
  if (hexadecimal) {
    if (!_hexFormat.hasMatch(secret)) throw const FormatException('OTP secret');
    hex = secret;
  } else {
    final base32 = secret.toUpperCase();
    if (!_base32Format.hasMatch(base32)) {
      throw const FormatException('OTP secret');
    }
    final encoded = StringBuffer();
    var bits = 0;
    var buffer = 0;
    var padding = 0;
    for (final char in base32.split('')) {
      if (char == '=') padding++;
      buffer = (buffer << 5) | (char == '=' ? 0 : _base32.indexOf(char));
      bits += 5;
      while (bits >= 4) {
        bits -= 4;
        encoded.write(((buffer >>> bits) & 0xf).toRadixString(16));
      }
      buffer &= (1 << bits) - 1;
    }
    // Match the extension's handling of padded and legacy unpadded seeds.
    final remove = switch (padding) {
      0 => 0,
      6 => 8,
      4 => 6,
      3 => 4,
      1 => 2,
      _ => throw const FormatException('OTP padding'),
    };
    if (encoded.length <= remove) throw const FormatException('OTP secret');
    hex = encoded.toString().substring(0, encoded.length - remove);
  }
  if (hex.length.isOdd) {
    hex = hex.endsWith('0') ? hex.substring(0, hex.length - 1) : '${hex}0';
  }
  if (hex.isEmpty) throw const FormatException('OTP secret');
  return hexDecode(hex);
}

int otpSeconds(DateTime time) => (time.millisecondsSinceEpoch / 1000).round();

String generateOtp(OtpEntry entry, DateTime time) {
  final key = _decodeSecret(entry.secret, entry.hexadecimal);
  final counter = entry.counterBased
      ? entry.counter
      : otpSeconds(time) ~/ entry.period;
  final movingFactor = (ByteData(
    8,
  )..setUint64(0, counter, Endian.big)).buffer.asUint8List();
  final signature = switch (entry.algorithm) {
    'SHA1' => Hmac(sha1, key).convert(movingFactor).bytes,
    'SHA256' => Hmac(sha256, key).convert(movingFactor).bytes,
    'SHA512' => Hmac(sha512, key).convert(movingFactor).bytes,
    'GOST3411_2012_256' => streebogHmac(key, movingFactor, short: true),
    'GOST3411_2012_512' => streebogHmac(key, movingFactor, short: false),
    _ => throw const FormatException('OTP algorithm'),
  };
  final offset = signature.last & 0xf;
  var value =
      ((signature[offset] & 0x7f) << 24) |
      (signature[offset + 1] << 16) |
      (signature[offset + 2] << 8) |
      signature[offset + 3];
  if (entry.type == 'steam') {
    final code = StringBuffer();
    for (var i = 0; i < 5; i++) {
      code.write(_steamAlphabet[value % _steamAlphabet.length]);
      value ~/= _steamAlphabet.length;
    }
    return code.toString();
  }
  final digits = entry.type == 'battle' ? 8 : entry.digits;
  final padded = value.toString().padLeft(digits, '0');
  return padded.substring(padded.length - digits);
}

OtpEntry parseOtpUri(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.scheme != 'otpauth' ||
      (uri.host != 'totp' && uri.host != 'hotp')) {
    throw const FormatException('OTP link');
  }
  final params = uri.queryParameters;
  final label = uri.pathSegments.join('/');
  final separator = label.indexOf(':');
  final entry = OtpEntry.fromJson({
    'type': uri.host,
    'algorithm': (params['algorithm'] ?? 'SHA1').toUpperCase(),
    'secret': params['secret'],
    'issuer':
        params['issuer'] ??
        (separator < 0 ? '' : label.substring(0, separator)),
    'account': separator < 0 ? label : label.substring(separator + 1).trim(),
    'digits': int.tryParse(params['digits'] ?? '6'),
    'period': int.tryParse(params['period'] ?? '30'),
    'counter': int.tryParse(params['counter'] ?? '0'),
    'pinned': false,
  });
  _decodeSecret(entry.secret, entry.hexadecimal);
  return entry;
}

bool isValidOtpSecret(OtpEntry entry) {
  try {
    _decodeSecret(entry.secret, entry.hexadecimal);
    return true;
  } on FormatException {
    return false;
  }
}
