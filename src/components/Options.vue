<template>
  <div>
    <private-sync-settings v-if="privateSyncAvailable" :key="resetCount" />
    <h2>{{ i18n.delete_all }}</h2>
    <p>{{ i18n.delete_all_warning }}</p>
    <input type="checkbox" id="checkbox" v-model="deleteConfirm" />
    <label for="checkbox">{{ i18n.confirm_delete_all }}</label>
    <br />
    <br />
    <button v-on:click="deleteEverything()" v-bind:disabled="!deleteConfirm">
      {{ i18n.delete_all }}
    </button>
    <br />
    <p v-show="deleteComplete">{{ i18n.updateSuccess }}</p>
  </div>
</template>
<script lang="ts">
import Vue from "vue";
import PrivateSyncSettings from "./PrivateSyncSettings.vue";
import { withEntryStorageLock } from "../models/entry-storage-lock";
import { resetLocalVault } from "../models/settings";
import {
  requestPrivateSync,
  supportsPrivateSync,
} from "../models/private-sync-messages";

export default Vue.extend({
  components: { PrivateSyncSettings },
  data: function () {
    return {
      privateSyncAvailable: supportsPrivateSync(),
      deleteConfirm: false,
      deleteComplete: false,
      resetCount: 0,
    };
  },
  methods: {
    async deleteEverything() {
      if (this.privateSyncAvailable) {
        const reply = await requestPrivateSync({ privateSync: "disconnect" });
        if (!("status" in reply)) return;
      }
      await withEntryStorageLock(resetLocalVault);
      localStorage.clear();
      chrome.runtime.sendMessage({ action: "lock" });
      this.resetCount++;
      this.deleteConfirm = false;
      this.deleteComplete = true;
    },
  },
});
</script>
