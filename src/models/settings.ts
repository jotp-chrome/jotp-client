import isEqual from "lodash/isEqual";
import { CHROME_SYNC_CONNECTION_KEY } from "./sync-connection-key";
import { isKey, isOldKey, isStoredEntry } from "./entry-record";

interface UserSettingsData {
  advisorIgnoreList?: string[];
  autofill?: boolean;
  autolock?: number;
  enableContextMenu?: boolean;
  encodedPhrase?: string;
  lastRemindingBackupTime?: number;
  offset?: number;
  smartFilter?: boolean;
  theme?: string;
  zoom?: number;
}

const settingKeys: (keyof UserSettingsData)[] = [
  "advisorIgnoreList",
  "autofill",
  "autolock",
  "enableContextMenu",
  "encodedPhrase",
  "lastRemindingBackupTime",
  "offset",
  "smartFilter",
  "theme",
  "zoom",
];
const migrationKey = "JOTP.LocalVaultMigrated";
const archiveKey = "JOTP.LegacyLocalVault";

function keepSettings(values: UserSettingsData = {}): UserSettingsData {
  return Object.fromEntries(
    settingKeys
      .filter((key) => values[key] !== undefined)
      .map((key) => [key, values[key]])
  );
}

function vaultRecords(data: Record<string, unknown>) {
  return Object.fromEntries(
    Object.entries(data).filter(
      ([name, value]) =>
        isStoredEntry(value) ||
        isKey(value) ||
        (name === "key" && isOldKey(value))
    )
  );
}

// Older JOTP builds selected a Chrome storage area. Copy the previously
// active vault once so upgrades work offline and preserve encrypted entries.
async function migrateLegacyVault({
  legacyLocation,
  finalize,
}: {
  legacyLocation?: string;
  finalize?: boolean;
}) {
  const local = await chrome.storage.local.get();
  if (local[migrationKey]) return;

  const storedSettings = local.UserSettings || {};
  const managedLocation = await new Promise<unknown>((resolve) => {
    if (!chrome.storage.managed) {
      resolve(undefined);
      return;
    }
    chrome.storage.managed.get("storageArea", (managed) => {
      resolve(chrome.runtime.lastError ? undefined : managed?.storageArea);
    });
  });
  const location =
    managedLocation === "sync" || managedLocation === "local"
      ? managedLocation
      : storedSettings.storageLocation || legacyLocation;
  const localVault = vaultRecords(local);
  const hasLocalVault = Object.keys(localVault).length > 0;
  const inferSync = !location && !!local.UserSettings && !hasLocalVault;
  const legacy =
    location === "sync" || inferSync ? await chrome.storage.sync.get() : {};
  const cloudVault = vaultRecords(legacy);
  const hasLegacyVault = Object.keys(cloudVault).length > 0;
  if (
    !finalize &&
    location === "sync" &&
    !hasLegacyVault &&
    !hasLocalVault &&
    !legacy.UserSettings
  ) {
    return;
  }
  const useLegacy =
    hasLegacyVault &&
    (location === "sync" || (inferSync && !legacy[CHROME_SYNC_CONNECTION_KEY]));
  const updates: Record<string, unknown> = {
    UserSettings: keepSettings({
      ...(location === "sync" || useLegacy ? legacy.UserSettings : {}),
      ...storedSettings,
    }),
  };

  const archivedIds: string[] = [];
  if (useLegacy) {
    for (const [id, record] of Object.entries(cloudVault)) {
      if (id !== "__proto__") updates[id] = record;
    }
    const displaced = Object.entries(localVault).filter(
      ([id, entry]) => !isEqual(entry, cloudVault[id])
    );
    if (displaced.length) {
      // This also keeps local password keys together with displaced entries.
      updates[archiveKey] = {
        ...Object.fromEntries(displaced),
        ...local[archiveKey],
      };
      archivedIds.push(
        ...displaced.map(([id]) => id).filter((id) => !(id in cloudVault))
      );
    }
  }
  await chrome.storage.local.set(updates);
  const saved = await chrome.storage.local.get(Object.keys(updates));
  if (!isEqual(saved, updates))
    throw new Error("Could not verify the local vault migration.");
  if (archivedIds.length) await chrome.storage.local.remove(archivedIds);
  await chrome.storage.local.set({ [migrationKey]: true });
}

export async function ensureLocalVault(
  options: {
    legacyLocation?: string;
    finalize?: boolean;
  } = {}
) {
  if ((await chrome.storage.local.get(migrationKey))[migrationKey]) return;
  if (typeof navigator !== "undefined" && navigator.locks) {
    await navigator.locks.request("jotp-migrate-local-vault", () =>
      migrateLegacyVault(options)
    );
  } else {
    await migrateLegacyVault(options);
  }
}

export async function resetLocalVault() {
  await chrome.storage.local.set({ [migrationKey]: true });
  const entries = await chrome.storage.local.get();
  await chrome.storage.local.remove(
    Object.keys(entries).filter((name) => name !== migrationKey)
  );
}

export class UserSettings {
  static items: UserSettingsData = {};

  static async updateItems() {
    await ensureLocalVault();
    UserSettings.items = keepSettings(
      (await chrome.storage.local.get("UserSettings")).UserSettings
    );
  }

  static async convertFromLocalStorage(data: Storage) {
    await ensureLocalVault({
      legacyLocation: data.getItem("storageLocation") || "sync",
    });
    await this.updateItems();
    const values = Object.fromEntries(
      settingKeys.flatMap((key) => {
        const raw = data.getItem(key);
        if (raw === null) return [];
        if (["autofill", "enableContextMenu", "smartFilter"].includes(key)) {
          return [[key, raw === "true"]];
        }
        if (
          ["autolock", "lastRemindingBackupTime", "offset", "zoom"].includes(
            key
          )
        ) {
          return [[key, Number(raw)]];
        }
        return [[key, key === "advisorIgnoreList" ? JSON.parse(raw) : raw]];
      })
    );
    UserSettings.items = { ...UserSettings.items, ...values };
    await UserSettings.commitItems();
  }

  static async commitItems() {
    await ensureLocalVault();
    const data = await chrome.storage.local.get(["UserSettings", migrationKey]);
    const settings = keepSettings(UserSettings.items);
    const pending =
      !data[migrationKey] && data.UserSettings?.storageLocation === "sync";
    await chrome.storage.local.set({
      UserSettings: pending
        ? { ...settings, storageLocation: "sync" }
        : settings,
    });
  }

  static async removeItem(key: keyof UserSettingsData) {
    await this.updateItems();
    delete UserSettings.items[key];
    await this.commitItems();
  }
}
