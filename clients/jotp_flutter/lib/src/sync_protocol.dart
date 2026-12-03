import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';

import 'models.dart';

const syncBatchSize = 50;
const _maxPayload = 65536;
const _maxResponseBytes = 4 * 1024 * 1024;
final _recordId = RegExp(r'^[0-9a-f]{64}$');
final _payload = RegExp(r'^[A-Za-z0-9_-]{16}\.[A-Za-z0-9_-]{22,}$');

String _base64(List<int> data) => base64UrlEncode(data).replaceAll('=', '');

class SealedData {
  static final _cipher = AesGcm.with256bits();

  static Future<String> encrypt(
    String value,
    SecretKey key,
    String context,
  ) async {
    final encrypted = await _cipher.encrypt(
      utf8.encode(value),
      secretKey: key,
      nonce: randomBytes(12),
      aad: utf8.encode(context),
    );
    return '${_base64(encrypted.nonce)}.${_base64([...encrypted.cipherText, ...encrypted.mac.bytes])}';
  }

  static Future<String> decrypt(
    String payload,
    SecretKey key,
    String context,
  ) async {
    if (!_payload.hasMatch(payload)) {
      throw const VaultException(VaultProblem.protocol);
    }
    final parts = payload.split('.');
    final nonce = base64Url.decode(base64Url.normalize(parts[0]));
    final encoded = base64Url.decode(base64Url.normalize(parts[1]));
    final end = encoded.length - 16;
    final decrypted = await _cipher.decrypt(
      SecretBox(
        encoded.sublist(0, end),
        nonce: nonce,
        mac: Mac(encoded.sublist(end)),
      ),
      secretKey: key,
      aad: utf8.encode(context),
    );
    return utf8.decode(decrypted);
  }
}

class WireRecord {
  const WireRecord(this.id, this.revision, this.payload);

  factory WireRecord.fromJson(Object? value) {
    final json = jsonObject(value);
    final id = json['id'];
    final revision = json['revision'];
    final payload = json['payload'];
    if (id is! String ||
        !_recordId.hasMatch(id) ||
        revision is! int ||
        revision < 1 ||
        revision > maxSyncInteger ||
        payload is! String ||
        payload.length > _maxPayload ||
        !_payload.hasMatch(payload)) {
      throw const VaultException(VaultProblem.protocol);
    }
    return WireRecord(id, revision, payload);
  }

  final String id;
  final int revision;
  final String payload;
}

class VaultWrite {
  const VaultWrite(this.id, this.base, this.payload);

  final String id;
  final int base;
  final String payload;

  Map<String, Object?> toJson() => {'id': id, 'base': base, 'payload': payload};
}

class SyncPage {
  const SyncPage(this.records, this.cursor, this.more);

  final List<WireRecord> records;
  final int cursor;
  final bool more;
}

class VaultCipher {
  const VaultCipher._(this._encryption, this._signing);

  static Future<VaultCipher> derive(String key) async {
    final input = SecretKey(hexDecode(key));
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final salt = utf8.encode('JOTP private sync v1');
    final encryption = await hkdf.deriveKey(
      secretKey: input,
      nonce: salt,
      info: utf8.encode('encryption'),
    );
    final identifiers = await hkdf.deriveKey(
      secretKey: input,
      nonce: salt,
      info: utf8.encode('identifiers'),
    );
    return VaultCipher._(
      encryption,
      hashes.Hmac(hashes.sha256, await identifiers.extractBytes()),
    );
  }

  final SecretKey _encryption;
  final hashes.Hmac _signing;

  String _sign(String value) => _signing.convert(utf8.encode(value)).toString();

  String get tag => _sign('vault');

  String wireId(String id) => _sign('record:$id');

  String? fingerprint(OtpEntry? entry) =>
      entry == null ? null : _sign('content:${jsonEncode(entry.toJson())}');

  Future<VaultWrite> encrypt(String id, OtpEntry? entry, int base) async {
    final remoteId = wireId(id);
    final payload = await SealedData.encrypt(
      jsonEncode({'id': id, 'entry': entry?.toJson()}),
      _encryption,
      remoteId,
    );
    if (payload.length > _maxPayload) {
      throw const VaultException(VaultProblem.protocol);
    }
    return VaultWrite(remoteId, base, payload);
  }

  Future<({String id, OtpEntry? entry})> decrypt(WireRecord record) async {
    try {
      final item = jsonObject(
        jsonDecode(
          await SealedData.decrypt(record.payload, _encryption, record.id),
        ),
      );
      final id = item['id'];
      if (id is! String ||
          !isEntryId(id) ||
          wireId(id) != record.id ||
          !item.containsKey('entry')) {
        throw const VaultException(VaultProblem.protocol);
      }
      return (
        id: id,
        entry: item['entry'] == null
            ? null
            : OtpEntry.fromJson(jsonObject(item['entry'])),
      );
    } catch (_) {
      throw const VaultException(VaultProblem.protocol);
    }
  }
}

abstract interface class SyncTransport {
  Future<SyncPage> pull(int after);
  Future<List<WireRecord>> push(List<VaultWrite> changes);
  void close();
}

class WorkerApi implements SyncTransport {
  WorkerApi(this.connection, this.tag, {HttpClient? client})
    : _client = client ?? HttpClient();

  final WorkerConnection connection;
  final String tag;
  final HttpClient _client;
  static const _timeout = Duration(seconds: 12);

  Future<Map<String, Object?>> _post(
    String path,
    Map<String, Object?> data,
  ) async {
    try {
      final request = await _client
          .postUrl(connection.endpoint.replace(path: path))
          .timeout(_timeout);
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer ${connection.token}',
      );
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.write(jsonEncode({'vault': tag, ...data}));
      final response = await request.close().timeout(_timeout);
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const VaultException(VaultProblem.credentials);
      }
      if (response.statusCode != 200 && response.statusCode != 409) {
        throw const VaultException(VaultProblem.service);
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_timeout)) {
        if (bytes.length + chunk.length > _maxResponseBytes) {
          throw const VaultException(VaultProblem.protocol);
        }
        bytes.add(chunk);
      }
      final result = jsonObject(jsonDecode(utf8.decode(bytes.takeBytes())));
      if (response.statusCode == 409) {
        throw VaultException(
          result['error'] == 'incorrect_key'
              ? VaultProblem.wrongKey
              : VaultProblem.protocol,
        );
      }
      return result;
    } on FormatException {
      throw const VaultException(VaultProblem.protocol);
    } on IOException {
      throw const VaultException(VaultProblem.network);
    } on TimeoutException {
      throw const VaultException(VaultProblem.network);
    }
  }

  @override
  Future<SyncPage> pull(int after) async {
    final response = await _post('/v1/pull', {'after': after});
    final items = response['records'];
    final more = response['more'];
    if (items is! List || items.length > syncBatchSize || more is! bool) {
      throw const VaultException(VaultProblem.protocol);
    }
    final records = items.map(WireRecord.fromJson).toList(growable: false);
    var cursor = after;
    for (final record in records) {
      if (record.revision <= cursor) {
        throw const VaultException(VaultProblem.protocol);
      }
      cursor = record.revision;
    }
    if (response['cursor'] != cursor || (more && cursor == after)) {
      throw const VaultException(VaultProblem.protocol);
    }
    return SyncPage(records, cursor, more);
  }

  @override
  Future<List<WireRecord>> push(List<VaultWrite> changes) async {
    final response = await _post('/v1/push', {
      'changes': [for (final change in changes) change.toJson()],
    });
    final items = response['records'];
    if (items is! List || items.length != changes.length) {
      throw const VaultException(VaultProblem.protocol);
    }
    final records = items.map(WireRecord.fromJson).toList(growable: false);
    for (var index = 0; index < records.length; index++) {
      if (records[index].id != changes[index].id ||
          records[index].revision < changes[index].base) {
        throw const VaultException(VaultProblem.protocol);
      }
    }
    return records;
  }

  @override
  void close() => _client.close(force: true);
}
