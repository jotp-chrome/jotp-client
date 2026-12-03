import { CHROME_SYNC_CONNECTION_KEY } from "./sync-connection-key";
import {
  newSyncKey,
  PrivateSyncConfig,
  PrivateSyncError,
  seal,
  syncEndpoint,
  unseal,
  validateSyncConfig,
} from "./private-sync-protocol";

interface SharedConnection {
  version: 1;
  endpoint: string;
  salt: string;
  payload: string;
}

const encoder = new TextEncoder();
const saltPattern = /^[a-f0-9]{64}$/;

export function supportsChromeConnectionSync() {
  return (
    !!chrome.storage?.sync &&
    /Chrome\//.test(navigator.userAgent) &&
    !/Edg\//.test(navigator.userAgent)
  );
}

export function validateConnectionPassphrase(passphrase: string) {
  if (passphrase.length < 12 || passphrase.length > 256) {
    throw new PrivateSyncError("share_passphrase");
  }
}

async function sharingKey(passphrase: string, salt: string) {
  const password = await crypto.subtle.importKey(
    "raw",
    encoder.encode(passphrase),
    "PBKDF2",
    false,
    ["deriveKey"]
  );
  return crypto.subtle.deriveKey(
    {
      name: "PBKDF2",
      salt: Uint8Array.from(salt.match(/../g) || [], (pair) =>
        parseInt(pair, 16)
      ),
      iterations: 600000,
      hash: "SHA-256",
    },
    password,
    { name: "AES-GCM", length: 256 },
    false,
    ["encrypt", "decrypt"]
  );
}

function associatedData(endpoint: string, salt: string) {
  return ["JOTP Chrome Sync v1", endpoint, salt].join("\n");
}

export async function encryptSharedConnection(
  input: PrivateSyncConfig,
  passphrase: string
): Promise<SharedConnection> {
  validateConnectionPassphrase(passphrase);
  const { endpoint, token, encryptionKey } = validateSyncConfig(input);
  const salt = newSyncKey();
  const key = await sharingKey(passphrase, salt);
  const payload = await seal(
    key,
    JSON.stringify({ token, encryptionKey }),
    associatedData(endpoint, salt)
  );
  return { version: 1, endpoint, salt, payload };
}

export async function decryptSharedConnection(
  shared: SharedConnection,
  passphrase: string,
  automatic: boolean
): Promise<PrivateSyncConfig> {
  validateConnectionPassphrase(passphrase);
  try {
    const key = await sharingKey(passphrase, shared.salt);
    const credentials = JSON.parse(
      await unseal(
        key,
        shared.payload,
        associatedData(shared.endpoint, shared.salt)
      )
    );
    return validateSyncConfig({
      ...credentials,
      endpoint: shared.endpoint,
      automatic,
    });
  } catch {
    throw new PrivateSyncError("chrome_unlock");
  }
}

export async function readSharedConnection(): Promise<
  SharedConnection | undefined
> {
  if (!supportsChromeConnectionSync()) return;
  let shared: Partial<SharedConnection> | undefined;
  try {
    shared = (await chrome.storage.sync.get(CHROME_SYNC_CONNECTION_KEY))[
      CHROME_SYNC_CONNECTION_KEY
    ];
  } catch {
    throw new PrivateSyncError("chrome_sync");
  }
  if (
    shared?.version !== 1 ||
    typeof shared.endpoint !== "string" ||
    typeof shared.salt !== "string" ||
    !saltPattern.test(shared.salt) ||
    typeof shared.payload !== "string" ||
    shared.payload.length > 1024 ||
    !/^[A-Za-z0-9_-]{16}\.[A-Za-z0-9_-]{22,}$/.test(shared.payload)
  )
    return;
  try {
    if (syncEndpoint(shared.endpoint).origin === shared.endpoint)
      return shared as SharedConnection;
  } catch {
    // A malformed entry from another Chrome profile cannot create a connection.
  }
  return undefined;
}

export async function writeSharedConnection(
  config: PrivateSyncConfig,
  passphrase: string
) {
  if (!supportsChromeConnectionSync())
    throw new PrivateSyncError("chrome_sync");
  const shared = await encryptSharedConnection(config, passphrase);
  try {
    await chrome.storage.sync.set({ [CHROME_SYNC_CONNECTION_KEY]: shared });
  } catch {
    throw new PrivateSyncError("chrome_sync");
  }
  return shared.salt;
}

export async function removeSharedConnection(salt: string) {
  const shared = await readSharedConnection();
  if (!shared || shared.salt !== salt)
    throw new PrivateSyncError("chrome_sync");
  try {
    await chrome.storage.sync.remove(CHROME_SYNC_CONNECTION_KEY);
  } catch {
    throw new PrivateSyncError("chrome_sync");
  }
}
