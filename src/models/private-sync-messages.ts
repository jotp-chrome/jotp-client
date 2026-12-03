import {
  PRIVATE_SYNC_ORIGINS,
  PrivateSyncConfig,
  PrivateSyncErrorCode,
} from "./private-sync-protocol";

export type PrivateSyncCommand =
  | { privateSync: "status" | "now" | "auto" | "disconnect" }
  | {
      privateSync: "connect";
      config: PrivateSyncConfig;
      sharePassphrase?: string;
    }
  | { privateSync: "share"; passphrase: string }
  | { privateSync: "restore"; passphrase: string; salt: string }
  | { privateSync: "remove-shared"; salt: string }
  | { privateSync: "automatic"; enabled: boolean }
  | {
      privateSync: "protect";
      protection?: { keyId: string; passphrase: string };
    }
  | { privateSync: "resolve"; id: string; useCloud: boolean };

export interface SyncConflict {
  id: string;
  local?: string | null;
  cloud?: string | null;
}

export interface PrivateSyncStatus {
  endpoint?: string;
  sharedConnection?: { endpoint: string; salt: string; current: boolean };
  automatic?: boolean;
  lastSyncedAt?: number;
  error?: PrivateSyncErrorCode;
  conflicts: SyncConflict[];
}

export type PrivateSyncReply =
  | { status: PrivateSyncStatus }
  | { error: PrivateSyncErrorCode };

export function supportsPrivateSync() {
  const manifest = chrome.runtime.getManifest?.();
  return (
    manifest?.optional_host_permissions?.includes(PRIVATE_SYNC_ORIGINS) === true
  );
}

export function requestPrivateSync(
  command: PrivateSyncCommand
): Promise<PrivateSyncReply> {
  return chrome.runtime.sendMessage(command);
}
