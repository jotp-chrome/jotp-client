import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';
import 'sync_protocol.dart';
import 'vault.dart';

class EncryptedVaultFile implements VaultStore {
  EncryptedVaultFile({
    required this.directory,
    required Future<String?> Function() readKey,
    required Future<void> Function(String) writeKey,
  }) : _readKey = readKey,
       _writeKey = writeKey;

  final Directory directory;
  final Future<String?> Function() _readKey;
  final Future<void> Function(String) _writeKey;
  static const _context = 'JOTP Apple local vault v1';

  File get _file => File('${directory.path}/vault-v1.enc');

  Future<SecretKey> _key({required bool existing}) async {
    final saved = await _readKey();
    if (saved != null) {
      final bytes = base64Decode(saved);
      if (bytes.length != 32) throw const VaultException(VaultProblem.storage);
      return SecretKey(bytes);
    }
    // A missing Keychain item must never cause an existing vault to be replaced.
    if (existing) throw const VaultException(VaultProblem.storage);
    final generated = randomBytes(32);
    await _writeKey(base64Encode(generated));
    return SecretKey(generated);
  }

  @override
  Future<VaultSnapshot> load() async {
    try {
      if (!await _file.exists()) return VaultSnapshot();
      final key = await _key(existing: true);
      final data = await SealedData.decrypt(
        await _file.readAsString(),
        key,
        _context,
      );
      return VaultSnapshot.fromJson(jsonObject(jsonDecode(data)));
    } catch (_) {
      throw const VaultException(VaultProblem.storage);
    }
  }

  @override
  Future<void> save(VaultSnapshot snapshot) async {
    File? temporary;
    try {
      final file = _file;
      final key = await _key(existing: await file.exists());
      final sealed = await SealedData.encrypt(
        jsonEncode(snapshot.toJson()),
        key,
        _context,
      );
      await directory.create(recursive: true);
      temporary = File('${file.path}.${hexEncode(randomBytes(8))}.tmp');
      await temporary.writeAsString(sealed, flush: true);
      await temporary.rename(file.path);
    } catch (_) {
      if (temporary != null) {
        try {
          if (await temporary.exists()) await temporary.delete();
        } on FileSystemException {
          // Only an encrypted temporary file can remain.
        }
      }
      throw const VaultException(VaultProblem.storage);
    }
  }
}

Future<VaultStore> createAppleVault() async {
  const keychain = FlutterSecureStorage(
    iOptions: IOSOptions(
      accountName: 'JOTP device vault',
      accessibility: KeychainAccessibility.unlocked_this_device,
      synchronizable: false,
    ),
    mOptions: MacOsOptions(
      accountName: 'JOTP device vault',
      usesDataProtectionKeychain: false,
      synchronizable: false,
    ),
  );
  const keyName = 'jotp.vault-key.v1';
  final support = await getApplicationSupportDirectory();
  return EncryptedVaultFile(
    directory: Directory('${support.path}/JOTP'),
    readKey: () => keychain.read(key: keyName),
    writeKey: (value) => keychain.write(key: keyName, value: value),
  );
}
