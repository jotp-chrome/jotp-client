import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jotp/src/connection_qr.dart';
import 'package:jotp/src/models.dart';

void main() {
  const token = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  const key = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
  const endpoint = 'https://jotp-sync.example.com';

  test('round-trips the full Cloudflare connection through a compact QR', () {
    final connection = WorkerConnection(
      endpoint: endpoint,
      token: token,
      encryptionKey: key,
    );
    final raw = encodeConnectionQr(connection);
    expect(raw, startsWith('jotp-sync://v1?'));
    final decoded = decodeConnectionQr(raw);
    expect(decoded.endpoint.origin, endpoint);
    expect(decoded.token, token);
    expect(decoded.encryptionKey, key);
  });

  test('accepts a JSON QR payload for forward compatibility', () {
    final raw = jsonEncode({
      'endpoint': endpoint,
      'token': token,
      'encryptionKey': key,
    });
    final decoded = decodeConnectionQr(raw);
    expect(decoded.endpoint.origin, endpoint);
    expect(decoded.token, token);
    expect(decoded.encryptionKey, key);
  });

  test('rejects a QR without all connection fields', () {
    expect(
      () => decodeConnectionQr('https://jotp-sync.example.com'),
      throwsFormatException,
    );
  });
}
