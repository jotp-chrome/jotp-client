import { Encryption } from "./encryption";
import { DataType, OTPAlgorithm, OTPEntry, OTPType } from "./otp";
import {
  isEntryId,
  normalizeSyncEntry,
  PrivateSyncConfig,
  PrivateSyncError,
  PrivateSyncErrorCode,
  protectCredentials,
  SyncEntry,
  VaultItem,
  WireRecord,
  unprotectCredentials,
  validateSyncConfig,
} from "./private-sync-protocol";
import { ensureLocalVault } from "./settings";
import { isStoredEntry } from "./entry-record";
import {
  BrowserStorage,
  EntryStorage,
  isOldKey,
  ManagedStorage,
} from "./storage";

export interface SyncVersion {
  id: string;
  revision: number;
  fingerprint: string | null;
}

export interface LocalProtection {
  keyId: string;
  passphrase: string;
}

type SyncCredentials = Pick<PrivateSyncConfig, "token" | "encryptionKey">;
export interface StoredSyncConfig {
  endpoint: string;
  automatic: boolean;
  credentials: SyncCredentials | { keyId: string; encrypted: string };
}

export interface SyncState {
  config: StoredSyncConfig;
  sharedConnectionSalt?: string;
  cursor: number;
  versions: Record<string, SyncVersion>;
  conflicts: Record<string, WireRecord>;
  lastSyncedAt?: number;
  error?: PrivateSyncErrorCode;
}

// Extension-origin IndexedDB keeps credentials out of Chrome Sync, exports,
// storage-area migrations and content scripts.
let database: Promise<IDBDatabase> | undefined;
function openDatabase() {
  if (!database) {
    database = new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open("jotp-private-sync", 1);
      request.onupgradeneeded = () => request.result.createObjectStore("sync");
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(new PrivateSyncError("storage"));
    }).catch((error) => {
      database = undefined;
      throw error;
    });
  }
  return database;
}

export async function getSyncState(): Promise<SyncState | undefined> {
  const db = await openDatabase();
  return new Promise((resolve, reject) => {
    const request = db.transaction("sync").objectStore("sync").get("current");
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(new PrivateSyncError("storage"));
  });
}

export async function saveSyncState(state?: SyncState) {
  const db = await openDatabase();
  await new Promise<void>((resolve, reject) => {
    const transaction = db.transaction("sync", "readwrite");
    transaction.oncomplete = () => resolve();
    transaction.onabort = () => reject(new PrivateSyncError("storage"));
    const storage = transaction.objectStore("sync");
    if (state) storage.put(state, "current");
    else storage.delete("current");
  });
}

export async function getLocalProtection(): Promise<
  LocalProtection | undefined
> {
  const keys = await BrowserStorage.getKeys();
  if (isOldKey(keys)) throw new PrivateSyncError("locked");
  if (keys.length === 0) return undefined;

  const { cachedPassphrase, cachedKeyId } = await chrome.storage.session.get([
    "cachedPassphrase",
    "cachedKeyId",
  ]);
  if (!cachedPassphrase || !keys.some((key) => key.id === cachedKeyId)) {
    throw new PrivateSyncError("locked");
  }
  return { keyId: cachedKeyId, passphrase: cachedPassphrase };
}

function protectionContext(endpoint: string, keyId: string) {
  return endpoint + "\n" + keyId;
}

export async function storeSyncConfig(
  { endpoint, automatic, token, encryptionKey }: PrivateSyncConfig,
  protection?: LocalProtection
): Promise<StoredSyncConfig> {
  const secrets = { token, encryptionKey };
  return {
    endpoint,
    automatic,
    credentials: protection
      ? {
          keyId: protection.keyId,
          encrypted: await protectCredentials(
            protection.passphrase,
            JSON.stringify(secrets),
            protectionContext(endpoint, protection.keyId)
          ),
        }
      : secrets,
  };
}

export async function loadSyncConfig(
  config: StoredSyncConfig
): Promise<PrivateSyncConfig> {
  const { endpoint, automatic, credentials } = config;
  if ("token" in credentials) return { endpoint, automatic, ...credentials };

  const { cachedKeyId, cachedPassphrase } = await chrome.storage.session.get([
    "cachedPassphrase",
    "cachedKeyId",
  ]);
  if (!cachedPassphrase || cachedKeyId !== credentials.keyId) {
    throw new PrivateSyncError("locked");
  }
  try {
    const secrets = JSON.parse(
      await unprotectCredentials(
        cachedPassphrase,
        credentials.encrypted,
        protectionContext(endpoint, credentials.keyId)
      )
    );
    return validateSyncConfig({ endpoint, automatic, ...secrets });
  } catch {
    throw new PrivateSyncError("locked");
  }
}

export async function checkSyncPolicy() {
  const [storage, exportsDisabled, backupDisabled] = await Promise.all([
    ManagedStorage.get<string>("storageArea"),
    ManagedStorage.get("disableExport", false),
    ManagedStorage.get("disableBackup", false),
  ]);
  if (storage === "sync" || exportsDisabled || backupDisabled) {
    throw new PrivateSyncError("policy");
  }
}

interface LocalEntry {
  value: SyncEntry;
  index: number;
}

export interface LocalVault {
  entries: Map<string, LocalEntry>;
  stored: Record<string, unknown>;
  encryption?: Encryption;
  nextIndex: number;
}

export async function readLocalVault(): Promise<LocalVault> {
  await ensureLocalVault();
  const stored = await chrome.storage.local.get();
  const protection = await getLocalProtection();
  const encryption = protection
    ? new Encryption(protection.passphrase, protection.keyId)
    : undefined;
  const rawEntries: Record<string, OTPStorage> = {};
  for (const [id, value] of Object.entries(stored)) {
    if (!isStoredEntry(value)) continue;
    if (!isEntryId(id)) throw new PrivateSyncError("storage");
    if (value.dataType === DataType.EncOTPStorage) {
      if (typeof value.data !== "string" || !value.data) {
        throw new PrivateSyncError("storage");
      }
      rawEntries[id] = { ...value };
    } else {
      if (typeof value.secret !== "string" || !value.secret) {
        throw new PrivateSyncError("storage");
      }
      rawEntries[id] = { ...value, hash: id };
    }
  }
  const entries = new Map<string, LocalEntry>();
  let nextIndex = 0;
  for (const entry of EntryStorage.parseEntries(rawEntries)) {
    if (
      entry.secret === null &&
      encryption &&
      entry.keyId === protection?.keyId
    ) {
      entry.applyEncryption(encryption);
    }
    if (!entry.secret) throw new PrivateSyncError("locked");
    entries.set(entry.hash, {
      value: normalizeSyncEntry({
        type: OTPType[entry.type] as SyncEntry["type"],
        algorithm: OTPAlgorithm[entry.algorithm] as SyncEntry["algorithm"],
        secret: entry.secret,
        issuer: entry.issuer,
        account: entry.account,
        digits: entry.digits,
        period: entry.period,
        counter: entry.counter,
        pinned: entry.pinned,
      }),
      index: entry.index,
    });
    if (Number.isSafeInteger(entry.index)) {
      nextIndex = Math.max(nextIndex, entry.index + 1);
    }
  }
  if (entries.size !== Object.keys(rawEntries).length) {
    throw new PrivateSyncError("storage");
  }
  return { entries, stored, encryption, nextIndex };
}

export async function applyLocalEntries(vault: LocalVault, items: VaultItem[]) {
  const writes: Record<string, OTPStorage> = {};
  const removals: string[] = [];
  for (const { id, entry } of items) {
    const current = vault.entries.get(id);
    if (!current && Object.prototype.hasOwnProperty.call(vault.stored, id)) {
      throw new PrivateSyncError("storage");
    }
    if (!entry) {
      if (current) removals.push(id);
      continue;
    }
    let counter = entry.counter;
    if (
      current &&
      (entry.type === "hotp" || entry.type === "hhex") &&
      current.value.type === entry.type &&
      current.value.secret === entry.secret
    ) {
      counter = Math.max(counter, current.value.counter);
    }
    const replacement = new OTPEntry(
      {
        ...entry,
        hash: id,
        index: current?.index ?? vault.nextIndex++,
        encrypted: false,
        counter,
        type: OTPType[entry.type],
        algorithm: OTPAlgorithm[entry.algorithm],
      },
      vault.encryption
    );
    writes[id] = EntryStorage.getOTPStorageFromEntry(replacement);
  }
  if (Object.keys(writes).length > 0) await chrome.storage.local.set(writes);
  if (removals.length > 0) await chrome.storage.local.remove(removals);
}
