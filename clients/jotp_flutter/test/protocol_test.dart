import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jotp/src/models.dart';
import 'package:jotp/src/otp.dart';
import 'package:jotp/src/streebog.dart';
import 'package:jotp/src/sync_protocol.dart';
import 'package:jotp/src/vault.dart';
import 'package:jotp/src/vault_storage.dart';

void main() {
  const seed = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

  test('TOTP and HOTP match the RFC test vectors', () {
    final time = DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true);
    expect(
      generateOtp(const OtpEntry(secret: seed, digits: 8), time),
      '94287082',
    );
    expect(
      generateOtp(const OtpEntry(secret: seed, type: 'hotp', counter: 1), time),
      '287082',
    );
    expect(
      generateOtp(
        const OtpEntry(
          type: 'hex',
          secret:
              '3132333435363738393031323334353637383930313233343536373839303132',
          algorithm: 'SHA256',
          digits: 8,
        ),
        time,
      ),
      '46119246',
    );
  });

  test('both Streebog HMAC variants match the Chrome implementation', () {
    final message = (ByteData(
      8,
    )..setUint64(0, 42, Endian.big)).buffer.asUint8List();
    final key = hexDecode('3132333435363738393031323334353637383930');
    expect(
      hexEncode(streebogHmac(key, message, short: true)),
      '6390fdbcbe85ce8112e588a877e95c271f9ebe9567686b62e56a422b14968140',
    );
    expect(
      hexEncode(streebogHmac(key, message, short: false)),
      '5c7a796e1ed898769b6c37af1a41224eb141c494ee8358067e905fee5dfe49101d6478a83103aee0bf126dfd6145e69cbf01c263a942a47bf195d67d017895e8',
    );
  });

  test(
    'decrypts a Web Crypto compatible Worker record and verifies its ID',
    () async {
      final cipher = await VaultCipher.derive('11' * 32);
      expect(
        cipher.tag,
        '025a5c1a7b3138e815dc5e0b55a08efa17be2550ce3c0b56bc15fa774962c70a',
      );
      const wireId =
          '2f45c84625f1ea046f1835e42a202269bf2dc3829579bd4ea2a5b6ed991e9517';
      const payload =
          'AAECAwQFBgcICQoL.kldkPciTNuU7khkRae4MHqkkqtV5rCiscbayee3KNAv7dTLlQTzltYYylBv2t1edVjC7nvV4bQ6su-nYe-drUWZBfX4v91UVfYXm4WNFwEMWu92ip-fPrx_UYVKogoKZ1hZpTs_vqnE5ER-VmLDwChyT4d3fhpt3OjPmsxIrJCMGwK12QsuJ14gGJk3hk-OF0YUW8ogATj8o2TdPJKQQ5clc1cMj-c073BbZi7Hi9oUyHNkkrHikp-XyIeJv4Mr6Zrfwin1a5Ha8WlJ7Xwy_CIluivt6v2oi';
      expect(cipher.wireId('entry-1'), wireId);
      final result = await cipher.decrypt(const WireRecord(wireId, 1, payload));
      expect(result.id, 'entry-1');
      expect(result.entry?.issuer, '示例');
      expect(result.entry?.secret, seed);
      final written = await cipher.encrypt(result.id, result.entry, 1);
      expect(written.id, wireId);
      expect(written.payload, isNot(payload));
      expect(
        (await cipher.decrypt(
          WireRecord(wireId, 2, written.payload),
        )).entry?.pinned,
        true,
      );
      await expectLater(
        cipher.decrypt(WireRecord(cipher.wireId('unrelated'), 1, payload)),
        throwsA(isA<VaultException>()),
      );
    },
  );

  test(
    'local vault is encrypted and survives an unavailable Keychain key',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'jotp-vault-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      String? key;
      final storage = EncryptedVaultFile(
        directory: directory,
        readKey: () async => key,
        writeKey: (value) async => key = value,
      );
      final vault = VaultSnapshot(
        entries: {'test-id': const OtpEntry(secret: seed)},
      );
      await storage.save(vault);
      final file = File('${directory.path}/vault-v1.enc');
      final ciphertext = await file.readAsString();
      expect(ciphertext, isNot(contains(seed)));
      expect((await storage.load()).entries['test-id']?.secret, seed);
      key = null;
      await expectLater(storage.load(), throwsA(isA<VaultException>()));
      await expectLater(
        storage.save(VaultSnapshot()),
        throwsA(isA<VaultException>()),
      );
      expect(await file.readAsString(), ciphertext);
    },
  );
}
