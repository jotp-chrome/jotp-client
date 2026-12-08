<template>
  <div>
    <div class="header">
      <span id="menuName">{{ i18n.settings }}</span>
      <div class="icon" id="i-close" v-on:click="hideMenu()">
        <IconArrowLeft />
      </div>
    </div>
    <div id="menuBody">
      <div class="menuList">
        <p v-bind:title="i18n.advisor" v-on:click="showInfo('AdvisorPage')">
          <span><IconAdvisor /></span>{{ i18n.advisor }}
        </p>
        <a
          href="permissions.html"
          target="_blank"
          style="text-decoration: none"
        >
          <p v-bind:title="i18n.permissions">
            <span><IconClipboardCheck /></span>{{ i18n.permissions }}
          </p>
        </a>
      </div>
      <div class="menuList">
        <p v-bind:title="i18n.backup" v-on:click="showInfo('BackupPage')">
          <span><IconExchange /></span>{{ i18n.backup }}
        </p>
        <p
          v-if="privateSyncAvailable"
          v-bind:title="i18n.private_sync"
          v-on:click="openCloudflareSync()"
        >
          <span><IconGlobe /></span>{{ i18n.private_sync }}
        </p>
        <p
          v-bind:title="i18n.security"
          v-on:click="showInfo('SetPasswordPage')"
        >
          <span><IconLock /></span>{{ i18n.security }}
        </p>
        <p
          v-bind:title="i18n.sync_clock"
          v-on:click="syncClock()"
          v-if="isSupported"
        >
          <span><IconSync /></span>{{ i18n.sync_clock }}
        </p>
        <p
          v-bind:title="i18n.resize_popup_page"
          v-on:click="showInfo('PreferencesPage')"
        >
          <span><IconWrench /></span>{{ i18n.resize_popup_page }}
        </p>
      </div>
    </div>
  </div>
</template>
<script lang="ts">
import Vue from "vue";
import { syncTimeWithGoogle } from "../../syncTime";

import IconArrowLeft from "../../../svg/arrow-left.svg";
import IconExchange from "../../../svg/exchange.svg";
import IconGlobe from "../../../svg/globe.svg";
import IconLock from "../../../svg/lock.svg";
import IconSync from "../../../svg/sync.svg";
import IconWrench from "../../../svg/wrench.svg";
import IconAdvisor from "../../../svg/lightbulb.svg";
import IconClipboardCheck from "../../../svg/clipboard-check.svg";
import { isSafari } from "../../browser";
import { supportsPrivateSync } from "../../models/private-sync-messages";
import { UserSettings } from "../../models/settings";

export default Vue.extend({
  components: {
    IconArrowLeft,
    IconExchange,
    IconGlobe,
    IconLock,
    IconSync,
    IconWrench,
    IconAdvisor,
    IconClipboardCheck,
  },
  computed: {
    isSupported: {
      get(): boolean {
        return !isSafari;
      },
    },
    privateSyncAvailable(): boolean {
      return supportsPrivateSync();
    },
  },
  methods: {
    hideMenu() {
      this.$store.commit("style/hideMenu");
    },
    showInfo(tab: string) {
      if (this.$store.getters["accounts/currentlyEncrypted"]) {
        if (tab === "SetPasswordPage") {
          this.$store.commit("notification/alert", this.i18n.phrase_incorrect);
          return;
        }
      }
      this.$store.commit("style/showInfo");
      this.$store.commit("currentView/changeView", tab);
      return;
    },
    openCloudflareSync() {
      void chrome.tabs.create({
        url: chrome.runtime.getURL("view/options.html"),
      });
    },
    syncClock() {
      chrome.permissions.request(
        { origins: ["https://www.google.com/"] },
        async (granted) => {
          if (granted) {
            await UserSettings.updateItems();
            const message = await syncTimeWithGoogle();
            this.$store.commit("notification/alert", this.i18n[message]);
          }
          return;
        }
      );
      return;
    },
  },
});
</script>
