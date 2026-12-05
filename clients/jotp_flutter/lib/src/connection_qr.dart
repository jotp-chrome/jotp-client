import 'dart:convert';

import 'models.dart';

const _scheme = 'jotp-sync';
const _version = '1';

/// Encodes the complete Cloudflare Worker connection into a QR payload.
///
/// The payload contains the Worker address, the service token and the vault
/// encryption key. Treat the resulting QR code as a secret.
String encodeConnectionQr(WorkerConnection connection) {
  return Uri(
    scheme: _scheme,
    host: 'v$_version',
    queryParameters: {
      'u': connection.endpoint.origin,
      't': connection.token,
      'e': connection.encryptionKey,
    },
  ).toString();
}

/// Parses either the compact `jotp-sync://v1?...` payload or a JSON object
/// with `endpoint`, `token` and `encryptionKey` fields.
WorkerConnection decodeConnectionQr(String raw) {
  final text = raw.trim();
  String? endpoint;
  String? token;
  String? encryptionKey;

  final uri = Uri.tryParse(text);
  if (uri != null && uri.scheme == _scheme && uri.host == 'v$_version') {
    endpoint = uri.queryParameters['u'];
    token = uri.queryParameters['t'];
    encryptionKey = uri.queryParameters['e'];
  } else {
    try {
      final json = jsonDecode(text);
      if (json is Map) {
        endpoint = json['endpoint'] as String? ?? json['u'] as String?;
        token = json['token'] as String? ?? json['t'] as String?;
        encryptionKey =
            json['encryptionKey'] as String? ?? json['e'] as String?;
      }
    } on FormatException {
      // Fall through to the validation error below.
    }
  }

  if (endpoint == null || token == null || encryptionKey == null) {
    throw const FormatException('二维码不是有效的 JOTP 同步配置');
  }
  return WorkerConnection(
    endpoint: endpoint,
    token: token,
    encryptionKey: encryptionKey,
  );
}
