import 'package:flutter_test/flutter_test.dart';
import 'package:jotp/src/models.dart';
import 'package:jotp/src/sync_protocol.dart';
import 'package:jotp/src/vault.dart';

class MemoryStore implements VaultStore {
  VaultSnapshot value = VaultSnapshot();

  @override
  Future<VaultSnapshot> load() async => value;

  @override
  Future<void> save(VaultSnapshot snapshot) async => value = snapshot;
}

class MemoryWorker implements SyncTransport {
  int last = 0;
  final values = <String, WireRecord>{};

  @override
  Future<SyncPage> pull(int after) async {
    final records =
        values.values.where((item) => item.revision > after).toList()
          ..sort((a, b) => a.revision.compareTo(b.revision));
    final page = records.take(syncBatchSize).toList();
    return SyncPage(
      page,
      page.lastOrNull?.revision ?? after,
      records.length > syncBatchSize,
    );
  }

  @override
  Future<List<WireRecord>> push(List<VaultWrite> changes) async => [
    for (final change in changes)
      if ((values[change.id]?.revision ?? 0) == change.base)
        values[change.id] = WireRecord(change.id, ++last, change.payload)
      else
        values[change.id]!,
  ];

  @override
  void close() {}
}

void main() {
  final connection = WorkerConnection(
    endpoint: 'https://jotp-sync.example.test',
    token: '88' * 32,
    encryptionKey: '99' * 32,
  );
  OtpEntry entry(String title) =>
      OtpEntry(issuer: title, secret: 'JBSWY3DPEHPK3PXP');

  test(
    'syncs independent entries, keeps collisions, and propagates deletion',
    () async {
      final worker = MemoryWorker();
      final first = JotpVault(MemoryStore(), transport: (_, _) => worker);
      final second = JotpVault(MemoryStore(), transport: (_, _) => worker);
      await first.saveEntry('account-a', entry('A'));
      await second.saveEntry('account-b', entry('B'));
      await first.connect(connection, automatic: true);
      await second.connect(connection, automatic: true);
      await first.synchronize();
      expect(
        first.state.entries.keys,
        unorderedEquals(['account-a', 'account-b']),
      );
      expect(
        second.state.entries.keys,
        unorderedEquals(['account-a', 'account-b']),
      );

      await first.saveEntry('account-a', entry('Edited on first'));
      await second.saveEntry('account-a', entry('Edited on second'));
      await first.synchronize();
      await second.synchronize();
      expect(second.state.entries['account-a']?.issuer, 'Edited on second');
      expect(
        second.state.conflicts['account-a']?.cloud?.issuer,
        'Edited on first',
      );

      await second.resolveConflict('account-a', useCloud: false);
      await second.synchronize();
      await first.synchronize();
      expect(first.state.entries['account-a']?.issuer, 'Edited on second');

      await first.deleteEntry('account-b');
      await first.synchronize();
      await second.synchronize();
      expect(second.state.entries.keys, ['account-a']);
      expect(second.state.versions['account-b']?.fingerprint, isNull);
    },
  );

  test(
    'protects a newer account when an editor was opened on an old value',
    () async {
      final vault = JotpVault(MemoryStore());
      final original = entry('Original');
      await vault.saveEntry('account', original);
      await vault.saveEntry('account', entry('More recent edit'));
      await expectLater(
        vault.saveEntry('account', entry('Stale editor'), basedOn: original),
        throwsA(
          isA<VaultException>().having(
            (error) => error.problem,
            'problem',
            VaultProblem.entryChanged,
          ),
        ),
      );
      expect(vault.state.entries['account']?.issuer, 'More recent edit');
    },
  );
}
