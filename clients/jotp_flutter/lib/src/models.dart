import 'dart:math';
import 'dart:typed_data';

const maxSyncInteger = 9007199254740991;
const otpTypes = ['totp', 'hotp', 'steam', 'battle', 'hex', 'hhex'];
const otpAlgorithms = [
  'SHA1',
  'SHA256',
  'SHA512',
  'GOST3411_2012_256',
  'GOST3411_2012_512',
];
final _hex256 = RegExp(r'^[0-9a-f]{64}$');
final _validId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
const _reservedIds = {
  'UserSettings',
  'LocalStorage',
  'key',
  '__proto__',
  'constructor',
  'prototype',
};

enum VaultProblem {
  address,
  credentials,
  wrongKey,
  network,
  service,
  protocol,
  storage,
  entryChanged,
}

class VaultException implements Exception {
  const VaultException(this.problem);

  final VaultProblem problem;

  @override
  String toString() => 'JOTP: ${problem.name}';
}

Map<String, Object?> jsonObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const VaultException(VaultProblem.protocol);
  }
  return value;
}

bool isEntryId(Object? value) =>
    value is String &&
    _validId.hasMatch(value) &&
    !_reservedIds.contains(value);

String hexEncode(Iterable<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

Uint8List hexDecode(String value) {
  return Uint8List.fromList([
    for (var index = 0; index < value.length; index += 2)
      int.parse(value.substring(index, index + 2), radix: 16),
  ]);
}

Uint8List randomBytes(int length) {
  final random = Random.secure();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}

String newEntryId() {
  final value = randomBytes(16);
  value[6] = (value[6] & 0x0f) | 0x40;
  value[8] = (value[8] & 0x3f) | 0x80;
  final hex = hexEncode(value);
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class WorkerConnection {
  const WorkerConnection._(this.endpoint, this.token, this.encryptionKey);

  factory WorkerConnection({
    required String endpoint,
    required String token,
    required String encryptionKey,
  }) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const VaultException(VaultProblem.address);
    }
    final serviceToken = token.trim().toLowerCase();
    final key = encryptionKey.trim().toLowerCase();
    if (!_hex256.hasMatch(serviceToken) ||
        !_hex256.hasMatch(key) ||
        serviceToken == key) {
      throw const VaultException(VaultProblem.credentials);
    }
    return WorkerConnection._(Uri.parse(uri.origin), serviceToken, key);
  }

  factory WorkerConnection.fromJson(Map<String, Object?> json) {
    return WorkerConnection(
      endpoint: json['endpoint'] as String,
      token: json['token'] as String,
      encryptionKey: json['encryptionKey'] as String,
    );
  }

  final Uri endpoint;
  final String token;
  final String encryptionKey;

  bool sameVault(WorkerConnection other) =>
      endpoint == other.endpoint && encryptionKey == other.encryptionKey;

  Map<String, Object?> toJson() => {
    'endpoint': endpoint.origin,
    'token': token,
    'encryptionKey': encryptionKey,
  };
}

class OtpEntry {
  const OtpEntry({
    required this.secret,
    this.type = 'totp',
    this.algorithm = 'SHA1',
    this.issuer = '',
    this.account = '',
    this.digits = 6,
    this.period = 30,
    this.counter = 0,
    this.pinned = false,
  });

  factory OtpEntry.fromJson(Map<String, Object?> json) {
    final type = json['type'];
    final algorithm = json['algorithm'];
    final secret = json['secret'];
    final issuer = json['issuer'];
    final account = json['account'];
    final digits = json['digits'];
    final period = json['period'];
    final counter = json['counter'];
    final pinned = json['pinned'];
    if (type is! String ||
        !otpTypes.contains(type) ||
        algorithm is! String ||
        !otpAlgorithms.contains(algorithm) ||
        secret is! String ||
        secret.isEmpty ||
        issuer is! String ||
        account is! String ||
        digits is! int ||
        digits < 1 ||
        digits > 10 ||
        period is! int ||
        period < 1 ||
        period > maxSyncInteger ||
        counter is! int ||
        counter < 0 ||
        counter > maxSyncInteger ||
        pinned is! bool) {
      throw const VaultException(VaultProblem.protocol);
    }
    return OtpEntry(
      secret: secret,
      type: type,
      algorithm: algorithm,
      issuer: issuer,
      account: account,
      digits: digits,
      period: period,
      counter: counter,
      pinned: pinned,
    );
  }

  final String secret;
  final String type;
  final String algorithm;
  final String issuer;
  final String account;
  final int digits;
  final int period;
  final int counter;
  final bool pinned;

  bool get counterBased => type == 'hotp' || type == 'hhex';

  bool get hexadecimal => type == 'hex' || type == 'hhex';

  String get title => issuer.isNotEmpty
      ? issuer
      : account.isNotEmpty
      ? account
      : '未命名账户';

  OtpEntry withCounter(int value) => OtpEntry(
    secret: secret,
    type: type,
    algorithm: algorithm,
    issuer: issuer,
    account: account,
    digits: digits,
    period: period,
    counter: value,
    pinned: pinned,
  );

  Map<String, Object?> toJson() => {
    'type': type,
    'algorithm': algorithm,
    'secret': secret,
    'issuer': issuer,
    'account': account,
    'digits': digits,
    'period': period,
    'counter': counter,
    'pinned': pinned,
  };
}
