import { withEntryStorageLock } from "./entry-storage-lock";
import { isStoredEntry } from "./entry-record";
import { ensureLocalVault } from "./settings";
import {
  decryptSharedConnection,
  readSharedConnection,
  removeSharedConnection,
  supportsChromeConnectionSync,
  validateConnectionPassphrase,
  writeSharedConnection,
} from "./private-sync-chrome";
import {
  PrivateSyncCommand,
  PrivateSyncReply,
  PrivateSyncStatus,
  supportsPrivateSync,
} from "./private-sync-messages";
import {
  PRIVATE_SYNC_BATCH_SIZE,
  PrivateSyncConfig,
  PrivateSyncError,
  SyncCipher,
  SyncEntry,
  SyncService,
  syncEndpoint,
  syncOrigin,
  validateSyncConfig,
  VaultItem,
  VaultWrite,
  WireRecord,
} from "./private-sync-protocol";
import {
  applyLocalEntries,
  checkSyncPolicy,
  getLocalProtection,
  getSyncState,
  loadSyncConfig,
  readLocalVault,
  saveSyncState,
  storeSyncConfig,
  SyncState,
} from "./private-sync-storage";

let queue = Promise.resolve();
let timer: ReturnType<typeof setTimeout> | undefined;

function errorCode(error: unknown) {
  return error instanceof PrivateSyncError ? error.code : "storage";
}

function enqueue<T>(operation: () => Promise<T>): Promise<T> {
  const result = queue.then(operation);
  queue = result.then(
    () => undefined,
    () => undefined
  );
  return result;
}

async function connectTransport(config: PrivateSyncConfig) {
  const allowed = await chrome.permissions.contains({
    origins: [syncOrigin(syncEndpoint(config.endpoint))],
  });
  if (!allowed) throw new PrivateSyncError("permission");
  const cipher = await SyncCipher.derive(config.encryptionKey);
  return {
    cipher,
    transport: new SyncService(config, await cipher.vaultTag()),
  };
}

function label(entry?: SyncEntry | null) {
  return entry
    ? [entry.issuer, entry.account].filter(Boolean).join(" · ")
    : null;
}

async function describe(state?: SyncState): Promise<PrivateSyncStatus> {
  const shared = await readSharedConnection().catch(() => undefined);
  const conflicts = Object.values(state?.conflicts || {}).map((record) => ({
    id: record.id,
  }));
  const status: PrivateSyncStatus = {
    endpoint: state?.config.endpoint,
    automatic: state?.config.automatic,
    lastSyncedAt: state?.lastSyncedAt,
    error: state?.error,
    sharedConnection: shared && {
      endpoint: shared.endpoint,
      salt: shared.salt,
      current: shared.salt === state?.sharedConnectionSalt,
    },
    conflicts,
  };
  if (!state || !conflicts.length) return status;

  try {
    const vault = await withEntryStorageLock(readLocalVault);
    const cipher = await SyncCipher.derive(
      (await loadSyncConfig(state.config)).encryptionKey
    );
    status.conflicts = await Promise.all(
      conflicts.map(async ({ id }) => {
        const cloud = await cipher.decrypt(state.conflicts[id]);
        return {
          id,
          local: label(vault.entries.get(cloud.id)?.value),
          cloud: label(cloud.entry),
        };
      })
    );
  } catch {
    // Conflict IDs remain available while local password protection is locked.
  }
  return status;
}

function publishEntriesChanged() {
  void chrome.runtime
    .sendMessage({ privateSyncEntriesChanged: true })
    .catch(() => undefined);
}

async function reconcile(
  state: SyncState,
  cipher: SyncCipher,
  records: WireRecord[],
  sent = new Map<string, string>()
) {
  if (!records.length) return;
  const incoming = await Promise.all(
    records.map(async (record) => ({
      record,
      item: await cipher.decrypt(record),
    }))
  );
  const changed = await withEntryStorageLock(async () => {
    const vault = await readLocalVault();
    const updates: VaultItem[] = [];
    for (const { record, item } of incoming) {
      const previous = state.versions[record.id];
      const existingConflict = state.conflicts[record.id];
      if (
        (previous && record.revision <= previous.revision) ||
        (existingConflict && record.revision < existingConflict.revision)
      ) {
        continue;
      }
      const remote = await cipher.fingerprint(item.entry);
      const local = await cipher.fingerprint(
        vault.entries.get(item.id)?.value ?? null
      );
      if (
        local !== remote &&
        sent.get(record.id) !== record.payload &&
        (!previous || remote !== previous.fingerprint)
      ) {
        if (local !== (previous?.fingerprint ?? null)) {
          state.conflicts[record.id] = record;
          continue;
        }
        updates.push(item);
      }
      state.versions[record.id] = {
        id: item.id,
        revision: record.revision,
        fingerprint: remote,
      };
      delete state.conflicts[record.id];
    }
    await applyLocalEntries(vault, updates);
    return updates.length > 0;
  });
  if (changed) publishEntriesChanged();
}

async function pendingWrites(
  state: SyncState,
  cipher: SyncCipher
): Promise<VaultWrite[]> {
  const vault = await withEntryStorageLock(readLocalVault);
  const items = new Map<string, VaultItem>();
  for (const [id, entry] of vault.entries) {
    items.set(await cipher.wireId(id), { id, entry: entry.value });
  }
  for (const [id, version] of Object.entries(state.versions)) {
    if (version.fingerprint === null || items.has(id)) continue;
    if (Object.prototype.hasOwnProperty.call(vault.stored, version.id)) {
      throw new PrivateSyncError("storage");
    }
    items.set(id, { id: version.id, entry: null });
  }

  const changes: VaultWrite[] = [];
  for (const [id, item] of items) {
    if (state.conflicts[id]) continue;
    const version = state.versions[id];
    if (
      (await cipher.fingerprint(item.entry)) !== (version?.fingerprint ?? null)
    ) {
      changes.push({
        id,
        base: version?.revision ?? 0,
        payload: await cipher.encrypt(id, item),
      });
    }
  }
  return changes;
}

async function synchronize(state: SyncState) {
  try {
    await checkSyncPolicy();
    // An encrypted local vault can synchronize after the usual JOTP unlock.
    await withEntryStorageLock(readLocalVault);
    const { cipher, transport } = await connectTransport(
      await loadSyncConfig(state.config)
    );
    await reconcile(state, cipher, Object.values(state.conflicts));
    let more: boolean;
    do {
      const page = await transport.pull(state.cursor);
      await reconcile(state, cipher, page.records);
      state.cursor = page.cursor;
      await saveSyncState(state);
      more = page.more;
    } while (more);

    const writes = await pendingWrites(state, cipher);
    for (
      let offset = 0;
      offset < writes.length;
      offset += PRIVATE_SYNC_BATCH_SIZE
    ) {
      const batch = writes.slice(offset, offset + PRIVATE_SYNC_BATCH_SIZE);
      const records = await transport.push(batch);
      await reconcile(
        state,
        cipher,
        records,
        new Map(batch.map((change) => [change.id, change.payload]))
      );
      await saveSyncState(state);
    }
    state.lastSyncedAt = Date.now();
    delete state.error;
  } catch (error) {
    state.error = errorCode(error);
    // Reconciliation might have modified its in-memory metadata before a
    // local storage operation failed. Preserve the last durable cursor.
    const durable = await getSyncState();
    if (durable) await saveSyncState({ ...durable, error: state.error });
    return;
  }
  await saveSyncState(state);
}

async function connect(
  input: PrivateSyncConfig,
  existing?: SyncState,
  sharedConnectionSalt?: string
) {
  await checkSyncPolicy();
  const config = validateSyncConfig(input);
  await withEntryStorageLock(getLocalProtection);
  const previous = existing && (await loadSyncConfig(existing.config));
  const sameVault =
    previous?.endpoint === config.endpoint &&
    previous.encryptionKey === config.encryptionKey;
  const { cipher, transport } = await connectTransport(config);
  const page = await transport.pull(0);
  await Promise.all(page.records.map((record) => cipher.decrypt(record)));
  const stored = await withEntryStorageLock(async () => {
    await ensureLocalVault({ finalize: true });
    return storeSyncConfig(config, await getLocalProtection());
  });
  const state: SyncState = {
    ...(sameVault && existing
      ? existing
      : { cursor: 0, versions: {}, conflicts: {} }),
    config: stored,
    sharedConnectionSalt,
  };
  await saveSyncState(state);
  await synchronize(state);
  return state;
}

async function shareConnection(state: SyncState, passphrase: string) {
  await checkSyncPolicy();
  const config = await loadSyncConfig(state.config);
  const salt = await writeSharedConnection(config, passphrase);
  // Sync may have reported an error and kept a previously committed cursor.
  const saved = await getSyncState();
  if (saved) await saveSyncState({ ...saved, sharedConnectionSalt: salt });
}

async function resolveConflict(
  state: SyncState,
  id: string,
  useCloud: boolean
) {
  await checkSyncPolicy();
  if (!/^[a-f0-9]{64}$/.test(id) || !state.conflicts[id]) {
    throw new PrivateSyncError("conflict");
  }
  const record = state.conflicts[id];
  const cipher = await SyncCipher.derive(
    (await loadSyncConfig(state.config)).encryptionKey
  );
  const item = await cipher.decrypt(record);
  await withEntryStorageLock(async () => {
    const vault = await readLocalVault();
    if (useCloud) await applyLocalEntries(vault, [item]);
    state.versions[id] = {
      id: item.id,
      revision: record.revision,
      fingerprint: await cipher.fingerprint(item.entry),
    };
    delete state.conflicts[id];
    await saveSyncState(state);
  });
  if (useCloud) publishEntriesChanged();
  await synchronize(state);
}

async function runCommand(command: PrivateSyncCommand) {
  const state = await getSyncState();
  switch (command.privateSync) {
    case "connect": {
      if (state) throw new PrivateSyncError("storage");
      if (command.sharePassphrase) {
        if (!supportsChromeConnectionSync())
          throw new PrivateSyncError("chrome_sync");
        validateConnectionPassphrase(command.sharePassphrase);
      }
      const connected = await connect(command.config);
      if (command.sharePassphrase) {
        await shareConnection(connected, command.sharePassphrase);
      }
      break;
    }
    case "share":
      if (!state) throw new PrivateSyncError("storage");
      await shareConnection(state, command.passphrase);
      break;
    case "restore": {
      await checkSyncPolicy();
      const shared = await readSharedConnection();
      if (!shared || shared.salt !== command.salt)
        throw new PrivateSyncError("chrome_sync");
      const config = await decryptSharedConnection(
        shared,
        command.passphrase,
        state?.config.automatic ?? true
      );
      await connect(config, state, shared.salt);
      break;
    }
    case "remove-shared":
      await removeSharedConnection(command.salt);
      break;
    case "disconnect":
      await saveSyncState();
      break;
    case "protect":
      if (state) {
        const protection =
          command.protection ??
          (await withEntryStorageLock(getLocalProtection));
        const previous = state.config.credentials;
        if (
          ("keyId" in previous ? previous.keyId : undefined) !==
          protection?.keyId
        ) {
          state.config = await storeSyncConfig(
            await loadSyncConfig(state.config),
            protection
          );
          await saveSyncState(state);
        }
      }
      break;
    case "automatic":
      if (state) {
        state.config.automatic = command.enabled === true;
        await saveSyncState(state);
        if (state.config.automatic) await synchronize(state);
      }
      break;
    case "now":
      if (state) await synchronize(state);
      break;
    case "auto":
      if (state?.config.automatic) await synchronize(state);
      break;
    case "resolve":
      if (!state) throw new PrivateSyncError("conflict");
      await resolveConflict(state, command.id, command.useCloud === true);
      break;
    case "status":
      return describe(state);
  }
  return describe(await getSyncState());
}

export function respondToPrivateSync(
  command: PrivateSyncCommand,
  sender: chrome.runtime.MessageSender,
  respond: (reply: PrivateSyncReply) => void
) {
  if (
    !supportsPrivateSync() ||
    sender.id !== chrome.runtime.id ||
    !sender.url?.startsWith(chrome.runtime.getURL("view/"))
  ) {
    respond({ error: "permission" });
    return;
  }
  void enqueue(() => runCommand(command)).then(
    (status) => respond({ status }),
    (error) => respond({ error: errorCode(error) })
  );
  return true;
}

export function schedulePrivateSync() {
  if (!supportsPrivateSync()) return;
  if (timer !== undefined) clearTimeout(timer);
  timer = setTimeout(() => {
    timer = undefined;
    void runAutomaticSync();
  }, 600);
}

const PRIVATE_SYNC_ALARM = "privateSync";

async function runAutomaticSync() {
  await enqueue(async () => {
    const state = await getSyncState();
    if (state?.config.automatic) await synchronize(state);
  }).catch(() => undefined);
}

export function registerPrivateSyncTriggers() {
  if (!supportsPrivateSync()) return;
  if (supportsChromeConnectionSync() && chrome.storage.sync.setAccessLevel) {
    void chrome.storage.sync
      .setAccessLevel({ accessLevel: "TRUSTED_CONTEXTS" })
      .catch(() => undefined);
  }
  chrome.runtime.onStartup.addListener(schedulePrivateSync);
  chrome.alarms.create(PRIVATE_SYNC_ALARM, { periodInMinutes: 1 });
  chrome.alarms.onAlarm.addListener((alarm) => {
    if (alarm.name === PRIVATE_SYNC_ALARM) void runAutomaticSync();
  });
  chrome.storage.onChanged.addListener((changes, area) => {
    if (
      area === "local" &&
      Object.values(changes).some(
        (change) =>
          isStoredEntry(change.oldValue) || isStoredEntry(change.newValue)
      )
    ) {
      schedulePrivateSync();
    }
  });
  // An extension can be activated after Chrome's profile startup event.
  schedulePrivateSync();
}
