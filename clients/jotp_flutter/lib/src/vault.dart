import 'dart:convert';
import 'dart:math';

import 'models.dart';
import 'sync_protocol.dart';

class EntryVersion {
  const EntryVersion(this.revision, this.fingerprint);

  factory EntryVersion.fromJson(Map<String, Object?> json) {
    return EntryVersion(
      json['revision'] as int,
      json['fingerprint'] as String?,
    );
  }

  final int revision;
  final String? fingerprint;

  Map<String, Object?> toJson() => {
    'revision': revision,
    'fingerprint': fingerprint,
  };
}

class EntryConflict {
  const EntryConflict(this.record, this.cloud);

  factory EntryConflict.fromJson(Map<String, Object?> json) {
    return EntryConflict(
      WireRecord.fromJson(json),
      json['cloud'] == null
          ? null
          : OtpEntry.fromJson(jsonObject(json['cloud'])),
    );
  }

  final WireRecord record;
  final OtpEntry? cloud;

  Map<String, Object?> toJson() => {
    'id': record.id,
    'revision': record.revision,
    'payload': record.payload,
    'cloud': cloud?.toJson(),
  };
}

Map<String, T> _readEntries<T>(
  Object? value,
  T Function(Map<String, Object?>) parse,
) {
  final data = jsonObject(value);
  if (data.keys.any((id) => !isEntryId(id))) {
    throw const VaultException(VaultProblem.storage);
  }
  return data.map((key, entry) => MapEntry(key, parse(jsonObject(entry))));
}

class VaultSnapshot {
  VaultSnapshot({
    this.connection,
    this.automatic = true,
    this.cursor = 0,
    this.lastSyncedAt,
    Map<String, OtpEntry> entries = const {},
    Map<String, EntryVersion> versions = const {},
    Map<String, EntryConflict> conflicts = const {},
  }) : entries = Map.unmodifiable(entries),
       versions = Map.unmodifiable(versions),
       conflicts = Map.unmodifiable(conflicts);

  factory VaultSnapshot.fromJson(Map<String, Object?> json) {
    if (json['format'] != 1) throw const VaultException(VaultProblem.storage);
    return VaultSnapshot(
      connection: json['connection'] == null
          ? null
          : WorkerConnection.fromJson(jsonObject(json['connection'])),
      automatic: json['automatic'] as bool,
      cursor: json['cursor'] as int,
      lastSyncedAt: json['lastSyncedAt'] as int?,
      entries: _readEntries(json['entries'], OtpEntry.fromJson),
      versions: _readEntries(json['versions'], EntryVersion.fromJson),
      conflicts: _readEntries(json['conflicts'], EntryConflict.fromJson),
    );
  }

  final WorkerConnection? connection;
  final bool automatic;
  final int cursor;
  final int? lastSyncedAt;
  final Map<String, OtpEntry> entries;
  final Map<String, EntryVersion> versions;
  final Map<String, EntryConflict> conflicts;

  VaultSnapshot copyWith({
    bool? automatic,
    int? cursor,
    int? lastSyncedAt,
    Map<String, OtpEntry>? entries,
    Map<String, EntryVersion>? versions,
    Map<String, EntryConflict>? conflicts,
  }) => VaultSnapshot(
    connection: connection,
    automatic: automatic ?? this.automatic,
    cursor: cursor ?? this.cursor,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    entries: entries ?? this.entries,
    versions: versions ?? this.versions,
    conflicts: conflicts ?? this.conflicts,
  );

  Map<String, Object?> toJson() => {
    'format': 1,
    'connection': connection?.toJson(),
    'automatic': automatic,
    'cursor': cursor,
    'lastSyncedAt': lastSyncedAt,
    'entries': entries.map((id, entry) => MapEntry(id, entry.toJson())),
    'versions': versions.map((id, version) => MapEntry(id, version.toJson())),
    'conflicts': conflicts.map(
      (id, conflict) => MapEntry(id, conflict.toJson()),
    ),
  };
}

abstract interface class VaultStore {
  Future<VaultSnapshot> load();
  Future<void> save(VaultSnapshot snapshot);
}

typedef CreateTransport =
    SyncTransport Function(WorkerConnection connection, String tag);

class JotpVault {
  JotpVault(this._store, {CreateTransport? transport})
    : _transport = transport ?? WorkerApi.new;

  final VaultStore _store;
  final CreateTransport _transport;
  VaultSnapshot _state = VaultSnapshot();
  Future<void> _queue = Future.value();

  VaultSnapshot get state => _state;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = _queue.then((_) => operation());
    _queue = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> initialize() => _serialize(() async {
    _state = await _store.load();
  });

  Future<void> _commit(VaultSnapshot snapshot) async {
    await _store.save(snapshot);
    _state = snapshot;
  }

  Future<void> connect(WorkerConnection connection, {required bool automatic}) {
    return _serialize(() async {
      final cipher = await VaultCipher.derive(connection.encryptionKey);
      final api = _transport(connection, cipher.tag);
      try {
        // Validate the destination before replacing the current connection.
        final first = await api.pull(0);
        for (final record in first.records) {
          await cipher.decrypt(record);
        }
        final sameVault = _state.connection?.sameVault(connection) == true;
        await _commit(
          VaultSnapshot(
            connection: connection,
            automatic: automatic,
            entries: _state.entries,
            versions: sameVault ? _state.versions : const {},
            conflicts: sameVault ? _state.conflicts : const {},
            cursor: sameVault ? _state.cursor : 0,
            lastSyncedAt: sameVault ? _state.lastSyncedAt : null,
          ),
        );
        await _exchange(api, cipher);
      } finally {
        api.close();
      }
    });
  }

  Future<void> disconnect() => _serialize(
    () => _commit(
      VaultSnapshot(entries: _state.entries, automatic: _state.automatic),
    ),
  );

  Future<void> setAutomatic(bool enabled) =>
      _serialize(() => _commit(_state.copyWith(automatic: enabled)));

  Future<void> saveEntry(String id, OtpEntry entry, {OtpEntry? basedOn}) =>
      _serialize(() {
        if (!isEntryId(id)) throw const VaultException(VaultProblem.protocol);
        final current = _state.entries[id];
        if (basedOn != null &&
            (current == null ||
                jsonEncode(current.toJson()) != jsonEncode(basedOn.toJson()))) {
          throw const VaultException(VaultProblem.entryChanged);
        }
        final checked = OtpEntry.fromJson(entry.toJson());
        final entries = {
          ..._state.entries,
          id: _preserveCounter(checked, current),
        };
        return _commit(_state.copyWith(entries: entries));
      });

  Future<void> deleteEntry(String id) => _serialize(() async {
    if (!_state.entries.containsKey(id)) return;
    final entries = {..._state.entries}..remove(id);
    await _commit(_state.copyWith(entries: entries));
  });

  Future<void> resolveConflict(String id, {required bool useCloud}) =>
      _serialize(() async {
        final conflict = _state.conflicts[id];
        final connection = _state.connection;
        if (conflict == null || connection == null) return;
        final cipher = await VaultCipher.derive(connection.encryptionKey);
        final entries = {..._state.entries};
        if (useCloud) _apply(entries, id, conflict.cloud);
        await _commit(
          _state.copyWith(
            entries: entries,
            versions: {
              ..._state.versions,
              id: EntryVersion(
                conflict.record.revision,
                cipher.fingerprint(conflict.cloud),
              ),
            },
            conflicts: {..._state.conflicts}..remove(id),
          ),
        );
      });

  Future<void> synchronize() => _serialize(() async {
    final connection = _state.connection;
    if (connection == null) return;
    final cipher = await VaultCipher.derive(connection.encryptionKey);
    final api = _transport(connection, cipher.tag);
    try {
      await _exchange(api, cipher);
    } finally {
      api.close();
    }
  });

  Future<void> _exchange(SyncTransport api, VaultCipher cipher) async {
    if (_state.conflicts.isNotEmpty) {
      await _commit(
        await _reconcile(
          cipher,
          _state.conflicts.values.map((conflict) => conflict.record),
        ),
      );
    }
    SyncPage page;
    do {
      page = await api.pull(_state.cursor);
      final updated = await _reconcile(cipher, page.records);
      await _commit(updated.copyWith(cursor: page.cursor));
    } while (page.more);

    final ids = {..._state.entries.keys, ..._state.versions.keys};
    final writes = <VaultWrite>[];
    for (final id in ids) {
      if (_state.conflicts.containsKey(id)) continue;
      final previous = _state.versions[id];
      final entry = _state.entries[id];
      if (cipher.fingerprint(entry) != previous?.fingerprint) {
        writes.add(await cipher.encrypt(id, entry, previous?.revision ?? 0));
      }
    }
    for (var index = 0; index < writes.length; index += syncBatchSize) {
      final batch = writes.sublist(
        index,
        min(index + syncBatchSize, writes.length),
      );
      await _commit(
        await _reconcile(
          cipher,
          await api.push(batch),
          sent: {for (final write in batch) write.id: write.payload},
        ),
      );
    }
    await _commit(
      _state.copyWith(lastSyncedAt: DateTime.now().millisecondsSinceEpoch),
    );
  }

  Future<VaultSnapshot> _reconcile(
    VaultCipher cipher,
    Iterable<WireRecord> records, {
    Map<String, String> sent = const {},
  }) async {
    final entries = {..._state.entries};
    final versions = {..._state.versions};
    final conflicts = {..._state.conflicts};
    for (final record in records) {
      final item = await cipher.decrypt(record);
      final previous = versions[item.id];
      if (record.revision <= (previous?.revision ?? 0) ||
          record.revision < (conflicts[item.id]?.record.revision ?? 0)) {
        continue;
      }

      final local = cipher.fingerprint(entries[item.id]);
      final remote = cipher.fingerprint(item.entry);
      final remoteChanged = previous == null || remote != previous.fingerprint;
      if (local != remote &&
          sent[record.id] != record.payload &&
          remoteChanged) {
        if (local != previous?.fingerprint) {
          conflicts[item.id] = EntryConflict(record, item.entry);
          continue;
        }
        _apply(entries, item.id, item.entry);
      }
      versions[item.id] = EntryVersion(record.revision, remote);
      conflicts.remove(item.id);
    }
    return _state.copyWith(
      entries: entries,
      versions: versions,
      conflicts: conflicts,
    );
  }

  void _apply(Map<String, OtpEntry> entries, String id, OtpEntry? incoming) {
    if (incoming == null) {
      entries.remove(id);
    } else {
      entries[id] = _preserveCounter(incoming, entries[id]);
    }
  }

  OtpEntry _preserveCounter(OtpEntry entry, OtpEntry? previous) {
    if (previous != null &&
        entry.counterBased &&
        previous.type == entry.type &&
        previous.secret == entry.secret &&
        previous.counter > entry.counter) {
      return entry.withCounter(previous.counter);
    }
    return entry;
  }
}
