import { Encryption } from "./encryption";
import { OTPEntry, OTPType, OTPAlgorithm, CodeState } from "./otp";
import { ensureLocalVault } from "./settings";
import { DataType } from "./otp";
import { withEntryStorageLock } from "./entry-storage-lock";
import { isKey, isOldKey, isStoredEntry } from "./entry-record";

export { isOldKey } from "./entry-record";

export class BrowserStorage {
  static async get(): Promise<Record<string, OTPStorage>> {
    await ensureLocalVault();
    const records: [string, OTPStorage][] = [];
    for (const [id, value] of Object.entries(
      await chrome.storage.local.get()
    )) {
      if (isStoredEntry(value)) records.push([id, value]);
    }
    return Object.fromEntries(records);
  }

  static async getKeys(): Promise<OldKey | Key[]> {
    await ensureLocalVault();
    const data = await chrome.storage.local.get();
    return isOldKey(data.key) ? data.key : Object.values(data).filter(isKey);
  }

  static async set(data: object) {
    await ensureLocalVault({ finalize: true });
    await chrome.storage.local.set(data);
  }

  static async remove(data: string | string[]) {
    await ensureLocalVault();
    await chrome.storage.local.remove(data);
  }
}

export class EntryStorage {
  static getOTPStorageFromEntry(
    entry: OTPEntry,
    unencrypted?: boolean
  ): OTPStorage {
    let secret: string;
    if (!entry.secret && entry.encData && entry.keyId) {
      return {
        dataType: DataType.EncOTPStorage,
        keyId: entry.keyId,
        data: entry.encData,
        index: entry.index,
      };
    } else if (entry.secret) {
      secret = entry.secret;
    } else {
      secret = "";
      console.warn("Invalid entry", entry);
    }

    let encrypted = entry.encryption?.getEncryptionStatus() || false;

    if (unencrypted && entry.secret) {
      secret = entry.secret;
      encrypted = false;
    }

    const storageItem: RawOTPStorage = {
      encrypted,
      hash: entry.hash,
      index: entry.index,
      type: OTPType[entry.type],
      secret,
    };

    if (entry.pinned) {
      storageItem.pinned = true;
    }

    if (entry.type === OTPType.hotp || entry.type === OTPType.hhex) {
      storageItem.counter = entry.counter;
    }

    if (entry.period && entry.period !== 30) {
      storageItem.period = entry.period;
    }

    if (entry.issuer) {
      storageItem.issuer = entry.issuer;
    }

    if (entry.account) {
      storageItem.account = entry.account;
    }

    if (entry.digits && entry.digits !== 6) {
      storageItem.digits = entry.digits;
    }

    if (entry.algorithm && entry.algorithm !== OTPAlgorithm.SHA1) {
      storageItem.algorithm = OTPAlgorithm[entry.algorithm];
    }

    if (entry.encryption?.getEncryptionKeyId()) {
      storageItem.keyId = entry.encryption.getEncryptionKeyId();
    }

    storageItem.dataType = DataType.OTPStorage;

    if (
      !unencrypted &&
      encrypted &&
      entry.encryption?.getEncryptionStatus() &&
      entry.encryption.getEncryptionKeyId()
    ) {
      const encData = entry.encryption.getEncryptedString(
        JSON.stringify(storageItem)
      );
      return {
        dataType: DataType.EncOTPStorage,
        data: encData,
        keyId: entry.encryption.getEncryptionKeyId(),
        index: entry.index,
      };
    } else if (encrypted) {
      console.error("Could not encrypt malformed entry: ", entry);
    }

    return storageItem;
  }

  private static ensureUniqueIndex(data: { [hash: string]: OTPStorage }) {
    const tempEntryArray: [hash: string, storage: OTPStorage][] = [];

    for (const hash of Object.keys(data)) {
      if (
        hash === "UserSettings" ||
        (data[hash] as { dataType: string }).dataType === "Key" ||
        !this.isValidEntry(data, hash)
      ) {
        continue;
      }
      tempEntryArray.push([hash, data[hash]]);
    }

    tempEntryArray.sort((a, b) => {
      return a[1].index - b[1].index;
    });

    let i = 0;
    const newData: { [hash: string]: OTPStorage } = tempEntryArray.reduce(
      (previous: { [hash: string]: OTPStorage }, entry) => {
        const mergedData = {
          ...previous,
          [entry[0]]: { ...entry[1], index: i },
        };

        i += 1;

        return mergedData;
      },
      {}
    );

    return newData;
  }

  private static isOTPStorage(entry: unknown) {
    if (typeof entry !== "object") {
      return false;
    }

    if (!entry || !("secret" in entry || "data" in entry)) {
      return false;
    }

    return true;
  }

  private static isValidEntry(
    _data: { [hash: string]: OTPStorage },
    hash: string
  ) {
    if (typeof _data[hash] !== "object") {
      console.log('Key "' + hash + '" is not an object');
      return false;
    } else {
      if (!this.isOTPStorage(_data[hash])) {
        console.log('Key "' + hash + '" is not OTPStorage');
        return false;
      }
      return true;
    }
  }

  static async hasEncryptionKey(): Promise<boolean> {
    const keys = await BrowserStorage.getKeys();
    if (isOldKey(keys)) {
      return true;
    } else {
      return keys.length !== 0;
    }
  }

  static getExport(data: OTPEntryInterface[], encrypted?: boolean) {
    try {
      const exportData: { [hash: string]: OTPStorage } = {};
      for (const entry of data) {
        // Skip unable-decrypted data
        if (entry.code === CodeState.Encrypted || !entry.secret) {
          continue;
        }

        exportData[entry.hash] = this.getOTPStorageFromEntry(entry, !encrypted);
      }
      return exportData;
    } catch (error) {
      return error;
    }
  }

  static async import(
    encryption: Encryption,
    data: { [hash: string]: RawOTPStorage }
  ) {
    await withEntryStorageLock(() => this.importEntries(encryption, data));
  }

  private static async importEntries(
    encryption: Encryption,
    data: { [hash: string]: RawOTPStorage }
  ) {
    let _data = await BrowserStorage.get();
    for (const hash of Object.keys(data)) {
      // never trust data import from user
      // data must be decrypted before calling this method
      if (!data[hash].secret || data[hash].encrypted) {
        // TODO: we need give a failed warning
        continue;
      }

      const rawType = data[hash].type;
      const rawAlgorithm = data[hash].algorithm;
      const type = Number(rawType) || OTPType[rawType as keyof typeof OTPType];
      const algorithm =
        Number(rawAlgorithm) ||
        OTPAlgorithm[
          String(rawAlgorithm).toUpperCase() as keyof typeof OTPAlgorithm
        ];
      const entryData: {
        account: string;
        encrypted: false;
        index: number;
        issuer: string;
        secret: string;
        type: OTPType;
        counter: number;
        period: number;
        hash: string;
        digits: number;
        algorithm: OTPAlgorithm;
        pinned: boolean;
      } = {
        type: typeof type === "number" && OTPType[type] ? type : OTPType.totp,
        index: data[hash].index || 0,
        issuer: data[hash].issuer || "",
        account: data[hash].account || "",
        encrypted: false,
        secret: data[hash].secret,
        counter: data[hash].counter || 0,
        period: data[hash].period || 30,
        digits: data[hash].digits || 6,
        algorithm:
          typeof algorithm === "number" && OTPAlgorithm[algorithm]
            ? algorithm
            : OTPAlgorithm.SHA1,
        pinned: data[hash].pinned || false,
        hash: data[hash].hash || hash,
      };

      if (isNaN(entryData.period) || entryData.period <= 0) {
        entryData.period = 30;
      }

      // If invalid digits, then use default.
      if (entryData.digits > 10 || entryData.digits < 1) {
        entryData.digits = 6;
      }

      if (/^(blz-|bliz-)/.test(entryData.secret)) {
        const secretMatches = entryData.secret.match(/^(blz-|bliz-)(.*)/);
        if (secretMatches && secretMatches.length >= 3) {
          entryData.secret = secretMatches[2];
          entryData.type = OTPType.battle;
        }
      }

      if (/^stm-/.test(entryData.secret)) {
        const secretMatches = entryData.secret.match(/^stm-(.*)/);
        if (secretMatches && secretMatches.length >= 2) {
          entryData.secret = secretMatches[1];
          entryData.type = OTPType.steam;
        }
      }

      if (
        !/^[a-z2-7]+=*$/i.test(entryData.secret) &&
        /^[0-9a-f]+$/i.test(entryData.secret) &&
        entryData.type === OTPType.totp
      ) {
        entryData.type = OTPType.hex;
      }

      if (
        !/^[a-z2-7]+=*$/i.test(entryData.secret) &&
        /^[0-9a-f]+$/i.test(entryData.secret) &&
        entryData.type === OTPType.hotp
      ) {
        entryData.type = OTPType.hhex;
      }

      // not a valid / old hash
      if (
        !/^[a-f0-9]{8}-?[a-f0-9]{4}-?4[a-f0-9]{3}-?[89ab][a-f0-9]{3}-?[a-f0-9]{12}$/.test(
          hash
        )
      ) {
        entryData.hash = crypto.randomUUID();
        delete data[hash];
      }

      const entry = new OTPEntry(entryData, encryption);
      _data[entryData.hash] = this.getOTPStorageFromEntry(entry);
    }
    _data = this.ensureUniqueIndex(_data);
    await BrowserStorage.set(_data);
  }

  static async add(entry: OTPEntry) {
    await withEntryStorageLock(() =>
      BrowserStorage.set({ [entry.hash]: this.getOTPStorageFromEntry(entry) })
    );
  }

  static async update(entry: OTPEntry) {
    await withEntryStorageLock(async () => {
      const data = await BrowserStorage.get();
      if (!Object.prototype.hasOwnProperty.call(data, entry.hash)) {
        throw new Error("Entry to change does not exist.");
      }
      data[entry.hash] = this.getOTPStorageFromEntry(entry);
      await BrowserStorage.set(this.ensureUniqueIndex(data));
    });
  }

  static async set(entries: OTPEntry[]) {
    await withEntryStorageLock(() => this.writeEntries(entries));
  }

  private static async writeEntries(
    entries: OTPEntry[],
    keys: Record<string, Key> = {}
  ) {
    const data = await BrowserStorage.get();
    entries.forEach((entry) => {
      const storageItem = this.getOTPStorageFromEntry(entry);
      data[entry.hash] = storageItem;
    });
    await BrowserStorage.set({ ...keys, ...this.ensureUniqueIndex(data) });
  }

  static async replaceEntryEncryption(
    prepare: (
      currentEntries: OTPEntry[]
    ) => {
      entries: OTPEntry[];
      keys: Record<string, Key>;
      removedKeys: string[];
    }
  ) {
    await withEntryStorageLock(async () => {
      const { entries, keys, removedKeys } = prepare(await this.get());
      await this.writeEntries(entries, keys);
      if (removedKeys.length > 0) await BrowserStorage.remove(removedKeys);
    });
  }

  static async reorder(entries: OTPEntry[]) {
    await withEntryStorageLock(async () => {
      const data = await BrowserStorage.get();
      const changes: Record<string, OTPStorage> = {};
      for (const entry of entries) {
        const current = data[entry.hash];
        if (this.isOTPStorage(current) && current.index !== entry.index) {
          changes[entry.hash] = { ...current, index: entry.index };
        }
      }
      if (Object.keys(changes).length) await BrowserStorage.set(changes);
    });
  }

  static async updatePresentation(
    entry: OTPEntry,
    field: "issuer" | "account" | "pinned"
  ) {
    await withEntryStorageLock(async () => {
      const data = await BrowserStorage.get();
      if (!this.isOTPStorage(data[entry.hash])) return;
      const [current] = this.parseEntries({ [entry.hash]: data[entry.hash] });
      if (entry.encryption) await current.applyEncryption(entry.encryption);
      if (!current.secret) return;
      Object.assign(current, { [field]: entry[field] });
      await BrowserStorage.set({
        [entry.hash]: this.getOTPStorageFromEntry(current),
      });
    });
  }

  static async get() {
    return this.parseEntries(await BrowserStorage.get());
  }

  static parseEntries(_data: Record<string, OTPStorage>) {
    const data: OTPEntry[] = [];

    for (const hash of Object.keys(_data)) {
      if (
        hash === "UserSettings" ||
        (_data[hash] as { dataType: string }).dataType === "Key" ||
        !this.isValidEntry(_data, hash)
      ) {
        continue;
      }

      const entryData = _data[hash];

      if (entryData.dataType === "EncOTPStorage") {
        data.push(
          new OTPEntry({
            encrypted: true,
            encData: entryData.data,
            keyId: entryData.keyId,
            hash,
            index: entryData.index,
          })
        );
        continue;
      }

      if (!entryData.hash) {
        entryData.hash = hash;
      }

      if (!entryData.type) {
        entryData.type = OTPType[OTPType.totp];
      }

      let type: OTPType;
      switch (entryData.type) {
        case "totp":
        case "hotp":
        case "battle":
        case "steam":
        case "hex":
        case "hhex":
          type = OTPType[entryData.type];
          break;
        default:
          // we need correct the type here
          // and save it
          type = OTPType.totp;
          entryData.type = OTPType[OTPType.totp];
      }

      let period: number | undefined;
      if (
        entryData.type === OTPType[OTPType.totp] &&
        entryData.period &&
        entryData.period > 0
      ) {
        period = entryData.period;
      }

      const entry = new OTPEntry({
        account: entryData.account,
        encrypted: entryData.encrypted,
        hash: entryData.hash,
        index: entryData.index,
        issuer: entryData.issuer,
        secret: entryData.secret,
        type,
        counter: entryData.counter,
        period,
        digits: entryData.digits ? Number(entryData.digits) : undefined,
        // @ts-expect-error - it's fine if this ends up undefined
        algorithm: OTPAlgorithm[entryData.algorithm],
        pinned: entryData.pinned,
      });

      data.push(entry);
    }

    data.sort((a, b) => {
      return a.index - b.index;
    });

    return data;
  }

  static async remove(hash: string) {
    await withEntryStorageLock(() => BrowserStorage.remove(hash));
  }

  static async delete(entry: OTPEntry) {
    await withEntryStorageLock(async () => {
      const data = await BrowserStorage.get();
      delete data[entry.hash];
      await BrowserStorage.remove(entry.hash);
      await BrowserStorage.set(this.ensureUniqueIndex(data));
    });
  }
}

export class ManagedStorage {
  static get<T>(key: string): T | undefined;
  static get<T>(key: string, defaultValue: T): T;
  static get<T>(key: string, defaultValue?: T) {
    const managedStoragePromise = new Promise(
      (resolve: (result: T | undefined) => void) => {
        if (chrome.storage.managed) {
          chrome.storage.managed.get((data) => {
            if (chrome.runtime.lastError) {
              return resolve(defaultValue);
            }
            if (data) {
              if (data[key]) {
                return resolve(data[key]);
              }
            }
            return resolve(defaultValue);
          });
        } else {
          // no available in Safari
          resolve(defaultValue);
        }
      }
    );

    const timeoutPromise = new Promise((resolve) => {
      setTimeout(() => resolve(defaultValue), 10);
    });

    return Promise.race([managedStoragePromise, timeoutPromise]);
  }
}
