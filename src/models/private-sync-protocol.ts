import { OTPAlgorithm, OTPType } from "./otp-types";

export const PRIVATE_SYNC_ORIGINS = "https://*/*";
export const PRIVATE_SYNC_BATCH_SIZE = 50;
const MAX_PAYLOAD_LENGTH = 65536;
const hex256 = /^[a-f0-9]{64}$/;
const encryptedPayload = /^[A-Za-z0-9_-]{16}\.[A-Za-z0-9_-]{22,}$/;
const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

export type PrivateSyncErrorCode =
  | "endpoint"
  | "permission"
  | "credentials"
  | "wrong_key"
  | "server"
  | "offline"
  | "protocol"
  | "policy"
  | "storage"
  | "locked"
  | "share_passphrase"
  | "chrome_sync"
  | "chrome_unlock"
  | "conflict";

export class PrivateSyncError extends Error {
  constructor(readonly code: PrivateSyncErrorCode) {
    super(code);
  }
}

export interface PrivateSyncConfig {
  endpoint: string;
  token: string;
  encryptionKey: string;
  automatic: boolean;
}

export interface SyncEntry {
  type: keyof typeof OTPType;
  algorithm: keyof typeof OTPAlgorithm;
  secret: string;
  issuer: string;
  account: string;
  digits: number;
  period: number;
  counter: number;
  pinned: boolean;
}

export interface VaultItem {
  id: string;
  entry: SyncEntry | null;
}

export interface WireRecord {
  id: string;
  revision: number;
  payload: string;
}

export interface VaultWrite {
  id: string;
  base: number;
  payload: string;
}

export function syncEndpoint(value: string): URL {
  let url: URL;
  try {
    url = new URL(value.trim());
  } catch {
    throw new PrivateSyncError("endpoint");
  }
  if (
    url.protocol !== "https:" ||
    url.username ||
    url.password ||
    url.pathname !== "/" ||
    url.search ||
    url.hash
  ) {
    throw new PrivateSyncError("endpoint");
  }
  return url;
}

export function syncOrigin(url: URL) {
  return `https://${url.hostname}/*`;
}

export function validateSyncConfig(
  input: PrivateSyncConfig
): PrivateSyncConfig {
  const token = input.token.trim().toLowerCase();
  const encryptionKey = input.encryptionKey.trim().toLowerCase();
  if (
    !hex256.test(token) ||
    !hex256.test(encryptionKey) ||
    token === encryptionKey
  ) {
    throw new PrivateSyncError("credentials");
  }
  return {
    endpoint: syncEndpoint(input.endpoint).origin,
    token,
    encryptionKey,
    automatic: input.automatic === true,
  };
}

function hex(bytes: ArrayBuffer | Uint8Array) {
  return Array.from(new Uint8Array(bytes))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

export function newSyncKey() {
  return hex(crypto.getRandomValues(new Uint8Array(32)));
}

function base64(bytes: ArrayBuffer | Uint8Array) {
  let binary = "";
  for (const byte of new Uint8Array(bytes)) binary += String.fromCharCode(byte);
  return btoa(binary)
    .replace(/=+$/, "")
    .replace(/\+/g, "-")
    .replace(/\//g, "_");
}

function fromBase64(value: string) {
  return Uint8Array.from(
    atob(value.replace(/-/g, "+").replace(/_/g, "/")),
    (char) => char.charCodeAt(0)
  );
}

export async function seal(
  key: CryptoKey,
  text: string,
  associatedData: string
) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv, additionalData: encoder.encode(associatedData) },
    key,
    encoder.encode(text)
  );
  return base64(iv) + "." + base64(encrypted);
}

export async function unseal(
  key: CryptoKey,
  payload: string,
  associatedData: string
) {
  const [iv, encrypted] = payload.split(".");
  const bytes = await crypto.subtle.decrypt(
    {
      name: "AES-GCM",
      iv: fromBase64(iv),
      additionalData: encoder.encode(associatedData),
    },
    key,
    fromBase64(encrypted)
  );
  return decoder.decode(bytes);
}

async function localCredentialKey(passphrase: string) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    encoder.encode("JOTP private sync local credentials v1:" + passphrase)
  );
  return crypto.subtle.importKey("raw", digest, "AES-GCM", false, [
    "encrypt",
    "decrypt",
  ]);
}

export function protectCredentials(
  passphrase: string,
  json: string,
  context: string
) {
  return localCredentialKey(passphrase).then((key) => seal(key, json, context));
}

export function unprotectCredentials(
  passphrase: string,
  ciphertext: string,
  context: string
) {
  return localCredentialKey(passphrase).then((key) =>
    unseal(key, ciphertext, context)
  );
}

export function isEntryId(value: unknown): value is string {
  return (
    typeof value === "string" &&
    /^[A-Za-z0-9_-]{1,128}$/.test(value) &&
    ![
      "UserSettings",
      "LocalStorage",
      "key",
      "__proto__",
      "constructor",
      "prototype",
    ].includes(value)
  );
}

export function normalizeSyncEntry(value: SyncEntry): SyncEntry {
  if (
    !value ||
    typeof OTPType[value.type] !== "number" ||
    typeof OTPAlgorithm[value.algorithm] !== "number" ||
    typeof value.secret !== "string" ||
    !value.secret ||
    typeof value.issuer !== "string" ||
    typeof value.account !== "string" ||
    !Number.isSafeInteger(value.digits) ||
    value.digits < 1 ||
    value.digits > 10 ||
    !Number.isSafeInteger(value.period) ||
    value.period <= 0 ||
    !Number.isSafeInteger(value.counter) ||
    value.counter < 0 ||
    typeof value.pinned !== "boolean"
  ) {
    throw new PrivateSyncError("protocol");
  }
  return {
    type: value.type,
    algorithm: value.algorithm,
    secret: value.secret,
    issuer: value.issuer,
    account: value.account,
    digits: value.digits,
    period: value.period,
    counter: value.counter,
    pinned: value.pinned,
  };
}

export class SyncCipher {
  private constructor(
    private readonly encryption: CryptoKey,
    private readonly signature: CryptoKey
  ) {}

  static async derive(secret: string) {
    const bytes = Uint8Array.from(secret.match(/.{2}/g) || [], (pair) =>
      parseInt(pair, 16)
    );
    const base = await crypto.subtle.importKey("raw", bytes, "HKDF", false, [
      "deriveKey",
    ]);
    const parameters = (info: string) => ({
      name: "HKDF",
      hash: "SHA-256",
      salt: encoder.encode("JOTP private sync v1"),
      info: encoder.encode(info),
    });
    const [encryption, signature] = await Promise.all([
      crypto.subtle.deriveKey(
        parameters("encryption"),
        base,
        { name: "AES-GCM", length: 256 },
        false,
        ["encrypt", "decrypt"]
      ),
      crypto.subtle.deriveKey(
        parameters("identifiers"),
        base,
        { name: "HMAC", hash: "SHA-256", length: 256 },
        false,
        ["sign"]
      ),
    ]);
    return new SyncCipher(encryption, signature);
  }

  private async sign(value: string) {
    return hex(
      await crypto.subtle.sign("HMAC", this.signature, encoder.encode(value))
    );
  }

  vaultTag() {
    return this.sign("vault");
  }

  wireId(id: string) {
    return this.sign("record:" + id);
  }

  fingerprint(entry: SyncEntry | null) {
    return entry
      ? this.sign("content:" + JSON.stringify(entry))
      : Promise.resolve(null);
  }

  async encrypt(wireId: string, item: VaultItem) {
    const payload = await seal(this.encryption, JSON.stringify(item), wireId);
    if (payload.length > MAX_PAYLOAD_LENGTH)
      throw new PrivateSyncError("protocol");
    return payload;
  }

  async decrypt(record: WireRecord): Promise<VaultItem> {
    try {
      const item = JSON.parse(
        await unseal(this.encryption, record.payload, record.id)
      );
      if (
        !item ||
        !isEntryId(item.id) ||
        (await this.wireId(item.id)) !== record.id
      ) {
        throw new PrivateSyncError("protocol");
      }
      return {
        id: item.id,
        entry: item.entry === null ? null : normalizeSyncEntry(item.entry),
      };
    } catch {
      throw new PrivateSyncError("protocol");
    }
  }
}

function isWireRecord(value: WireRecord | null): value is WireRecord {
  return (
    value !== null &&
    typeof value === "object" &&
    typeof value.id === "string" &&
    hex256.test(value.id) &&
    Number.isSafeInteger(value.revision) &&
    value.revision > 0 &&
    typeof value.payload === "string" &&
    value.payload.length <= MAX_PAYLOAD_LENGTH &&
    encryptedPayload.test(value.payload)
  );
}

export class SyncService {
  constructor(private config: PrivateSyncConfig, private tag: string) {}

  private async post<T>(path: string, data: object): Promise<T> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 12000);
    try {
      const response = await fetch(this.config.endpoint + path, {
        method: "POST",
        credentials: "omit",
        redirect: "error",
        cache: "no-store",
        signal: controller.signal,
        headers: {
          Authorization: "Bearer " + this.config.token,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ vault: this.tag, ...data }),
      });
      if (response.status === 401 || response.status === 403) {
        throw new PrivateSyncError("credentials");
      }
      if (response.status === 409) {
        const body = await response.json();
        throw new PrivateSyncError(
          body?.error === "incorrect_key" ? "wrong_key" : "protocol"
        );
      }
      if (!response.ok) throw new PrivateSyncError("server");
      try {
        return await response.json();
      } catch {
        throw new PrivateSyncError("protocol");
      }
    } catch (error) {
      if (error instanceof PrivateSyncError) throw error;
      throw new PrivateSyncError("offline");
    } finally {
      clearTimeout(timer);
    }
  }

  async pull(after: number) {
    const page = await this.post<{
      records: WireRecord[];
      cursor: number;
      more: boolean;
    }>("/v1/pull", { after });
    if (
      !page ||
      !Array.isArray(page.records) ||
      typeof page.more !== "boolean"
    ) {
      throw new PrivateSyncError("protocol");
    }
    let cursor = after;
    for (const record of page.records) {
      if (!isWireRecord(record) || record.revision <= cursor) {
        throw new PrivateSyncError("protocol");
      }
      cursor = record.revision;
    }
    if (
      page.records.length > PRIVATE_SYNC_BATCH_SIZE ||
      page.cursor !== cursor ||
      (page.more && cursor === after)
    ) {
      throw new PrivateSyncError("protocol");
    }
    return page;
  }

  async push(changes: VaultWrite[]) {
    const result = await this.post<{ records: WireRecord[] }>("/v1/push", {
      changes,
    });
    if (
      !result ||
      !Array.isArray(result.records) ||
      result.records.length !== changes.length ||
      result.records.some(
        (record, index) =>
          !isWireRecord(record) ||
          record.id !== changes[index].id ||
          record.revision < changes[index].base
      )
    ) {
      throw new PrivateSyncError("protocol");
    }
    return result.records;
  }
}
