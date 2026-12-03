<template>
  <section class="private-sync" aria-labelledby="private-sync-title">
    <h2 id="private-sync-title">{{ i18n.private_sync }}</h2>
    <form
      v-if="status.sharedConnection && !status.sharedConnection.current"
      class="private-sync-sharing"
      @submit.prevent="restoreConnection"
    >
      <h3>{{ i18n.private_sync_chrome_restore }}</h3>
      <p class="private-sync-endpoint">
        {{ status.sharedConnection.endpoint }}
      </p>
      <label for="private-sync-restore-passphrase">{{
        i18n.private_sync_chrome_passphrase
      }}</label>
      <input
        id="private-sync-restore-passphrase"
        v-model="restorePassphrase"
        type="password"
        autocomplete="off"
        minlength="12"
        maxlength="256"
        required
        :disabled="busy"
      />
      <button type="submit" :disabled="busy">
        {{
          status.endpoint
            ? i18n.private_sync_chrome_apply
            : i18n.private_sync_chrome_recover
        }}
      </button>
    </form>
    <form v-if="!status.endpoint" @submit.prevent="connect">
      <p>{{ i18n.private_sync_intro }}</p>
      <label for="private-sync-url">{{ i18n.private_sync_endpoint }}</label>
      <input
        id="private-sync-url"
        v-model="endpoint"
        type="url"
        placeholder="https://jotp-sync.example.com"
        required
        :disabled="busy"
      />
      <label for="private-sync-token">{{ i18n.private_sync_token }}</label>
      <input
        id="private-sync-token"
        v-model="token"
        type="password"
        autocomplete="off"
        required
        :disabled="busy"
      />
      <label for="private-sync-key">{{ i18n.private_sync_key }}</label>
      <div class="private-sync-key">
        <input
          id="private-sync-key"
          v-model="encryptionKey"
          :type="showKey ? 'text' : 'password'"
          autocomplete="off"
          required
          :disabled="busy"
        />
        <button type="button" :disabled="busy" @click="generateKey">
          {{ i18n.private_sync_generate }}
        </button>
      </div>
      <p>{{ i18n.private_sync_key_help }}</p>
      <template v-if="chromeConnectionSync && !status.sharedConnection">
        <label for="private-sync-share-passphrase">{{
          i18n.private_sync_chrome_optional_passphrase
        }}</label>
        <input
          id="private-sync-share-passphrase"
          v-model="sharePassphrase"
          type="password"
          autocomplete="new-password"
          minlength="12"
          maxlength="256"
          :disabled="busy"
        />
        <p>{{ i18n.private_sync_chrome_share_help }}</p>
      </template>
      <button type="submit" :disabled="busy">
        {{ i18n.private_sync_connect }}
      </button>
    </form>
    <div v-else>
      <p class="private-sync-endpoint">{{ status.endpoint }}</p>
      <label>
        <input
          type="checkbox"
          :checked="status.automatic"
          :disabled="busy"
          @change="setAutomatic($event.target.checked)"
        />
        {{ i18n.private_sync_automatic }}
      </label>
      <div class="private-sync-actions">
        <button :disabled="busy" @click="run({ privateSync: 'now' })">
          {{ i18n.private_sync_now }}
        </button>
        <button :disabled="busy" @click="run({ privateSync: 'disconnect' })">
          {{ i18n.private_sync_disconnect }}
        </button>
      </div>
      <p v-if="status.lastSyncedAt">
        {{ i18n.private_sync_last }} {{ lastSync }}
      </p>
      <form
        v-if="chromeConnectionSync"
        class="private-sync-sharing"
        @submit.prevent="shareConnection"
      >
        <h3>{{ i18n.private_sync_chrome_share }}</h3>
        <p v-if="status.sharedConnection && status.sharedConnection.current">
          {{ i18n.private_sync_chrome_saved }}
        </p>
        <label for="private-sync-share-passphrase">{{
          i18n.private_sync_chrome_passphrase
        }}</label>
        <input
          id="private-sync-share-passphrase"
          v-model="sharePassphrase"
          type="password"
          autocomplete="new-password"
          minlength="12"
          maxlength="256"
          required
          :disabled="busy"
        />
        <p>{{ i18n.private_sync_chrome_share_help }}</p>
        <div class="private-sync-actions">
          <button type="submit" :disabled="busy">
            {{
              status.sharedConnection
                ? i18n.private_sync_chrome_replace
                : i18n.private_sync_chrome_save
            }}
          </button>
          <button
            v-if="status.sharedConnection && status.sharedConnection.current"
            type="button"
            :disabled="busy"
            @click="
              run({
                privateSync: 'remove-shared',
                salt: status.sharedConnection.salt,
              })
            "
          >
            {{ i18n.private_sync_chrome_remove }}
          </button>
        </div>
      </form>
      <div v-if="status.conflicts.length">
        <h3>{{ i18n.private_sync_conflicts }}</h3>
        <ul class="private-sync-conflicts">
          <li v-for="record in status.conflicts" :key="record.id">
            <span v-if="record.local !== undefined">
              {{ i18n.private_sync_local }} {{ conflictName(record.local)
              }}<br />
              {{ i18n.private_sync_cloud }} {{ conflictName(record.cloud) }}
            </span>
            <span v-else>{{ record.id.slice(0, 8) }}</span>
            <div class="private-sync-actions">
              <button
                :disabled="busy || status.error === 'locked'"
                @click="resolve(record.id, false)"
              >
                {{ i18n.private_sync_keep_local }}
              </button>
              <button
                :disabled="busy || status.error === 'locked'"
                @click="resolve(record.id, true)"
              >
                {{ i18n.private_sync_use_cloud }}
              </button>
            </div>
          </li>
        </ul>
      </div>
    </div>
    <p v-if="busy" role="status">{{ i18n.private_sync_working }}</p>
    <p v-else-if="error || status.error" role="status">
      {{ i18n["private_sync_error_" + (error || status.error)] }}
    </p>
  </section>
</template>

<script lang="ts">
import Vue from "vue";
import { CHROME_SYNC_CONNECTION_KEY } from "../models/sync-connection-key";
import { supportsChromeConnectionSync } from "../models/private-sync-chrome";
import {
  PrivateSyncCommand,
  PrivateSyncStatus,
  requestPrivateSync,
} from "../models/private-sync-messages";
import {
  newSyncKey,
  PrivateSyncError,
  PrivateSyncErrorCode,
  syncEndpoint,
  syncOrigin,
  validateSyncConfig,
} from "../models/private-sync-protocol";

export default Vue.extend({
  data() {
    return {
      endpoint: "",
      token: "",
      encryptionKey: "",
      sharePassphrase: "",
      restorePassphrase: "",
      chromeConnectionSync: supportsChromeConnectionSync(),
      showKey: false,
      busy: false,
      error: "" as PrivateSyncErrorCode | "",
      status: { conflicts: [] } as PrivateSyncStatus,
    };
  },
  computed: {
    lastSync(): string {
      return this.status.lastSyncedAt
        ? new Date(this.status.lastSyncedAt).toLocaleString()
        : "";
    },
  },
  async mounted() {
    if (this.chromeConnectionSync) {
      chrome.storage.onChanged.addListener(this.onChromeConnectionChange);
    }
    await this.run({ privateSync: "status" });
    if (this.status.automatic) await this.run({ privateSync: "auto" });
  },
  beforeDestroy() {
    if (this.chromeConnectionSync) {
      chrome.storage.onChanged.removeListener(this.onChromeConnectionChange);
    }
  },
  methods: {
    generateKey() {
      this.encryptionKey = newSyncKey();
      this.showKey = true;
    },
    async connect() {
      try {
        this.error = "";
        const config = validateSyncConfig({
          endpoint: this.endpoint,
          token: this.token,
          encryptionKey: this.encryptionKey,
          automatic: true,
        });
        const granted = await chrome.permissions.request({
          origins: [syncOrigin(syncEndpoint(config.endpoint))],
        });
        if (!granted) throw new PrivateSyncError("permission");
        await this.run({
          privateSync: "connect",
          config,
          sharePassphrase: this.sharePassphrase || undefined,
        });
        if (this.status.endpoint) {
          this.token = "";
          this.encryptionKey = "";
          this.showKey = false;
          if (!this.error) this.sharePassphrase = "";
        }
      } catch (error) {
        this.error =
          error instanceof PrivateSyncError ? error.code : "permission";
      }
    },
    onChromeConnectionChange(
      changes: Record<string, chrome.storage.StorageChange>,
      area: string
    ) {
      if (area === "sync" && CHROME_SYNC_CONNECTION_KEY in changes) {
        void this.refreshStatus().catch(() => undefined);
      }
    },
    async refreshStatus() {
      const reply = await requestPrivateSync({ privateSync: "status" });
      if ("status" in reply) this.status = reply.status;
    },
    async restoreConnection() {
      const shared = this.status.sharedConnection;
      if (!shared) return;
      try {
        this.error = "";
        const granted = await chrome.permissions.request({
          origins: [syncOrigin(syncEndpoint(shared.endpoint))],
        });
        if (!granted) throw new PrivateSyncError("permission");
        await this.run({
          privateSync: "restore",
          passphrase: this.restorePassphrase,
          salt: shared.salt,
        });
        if (!this.error) this.restorePassphrase = "";
      } catch (error) {
        this.error =
          error instanceof PrivateSyncError ? error.code : "permission";
      }
    },
    async shareConnection() {
      await this.run({
        privateSync: "share",
        passphrase: this.sharePassphrase,
      });
      if (!this.error) this.sharePassphrase = "";
    },
    async run(command: PrivateSyncCommand) {
      this.busy = true;
      this.error = "";
      try {
        const reply = await requestPrivateSync(command);
        if ("status" in reply) {
          this.status = reply.status;
        } else {
          this.error = reply.error;
          if (command.privateSync === "connect") await this.refreshStatus();
        }
      } catch {
        this.error = "storage";
      } finally {
        this.busy = false;
      }
    },
    setAutomatic(enabled: boolean) {
      return this.run({ privateSync: "automatic", enabled });
    },
    resolve(id: string, useCloud: boolean) {
      return this.run({ privateSync: "resolve", id, useCloud });
    },
    conflictName(value?: string | null) {
      return value === null
        ? this.i18n.private_sync_removed
        : value || this.i18n.private_sync_unnamed;
    },
  },
});
</script>
