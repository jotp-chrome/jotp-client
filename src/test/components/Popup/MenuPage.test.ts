/// <reference types="chrome" />
import "mocha";
import { assert } from "chai";
import * as sinon from "sinon";
import { createLocalVue, mount } from "@vue/test-utils";
import Vuex from "vuex";
import MenuPage from "../../../components/Popup/MenuPage.vue";
import { CurrentView } from "../../../store/CurrentView";

const localVue = createLocalVue();
localVue.use(Vuex);
localVue.prototype.i18n = {
  settings: "Settings",
  advisor: "Advisor",
  permissions: "Permissions",
  backup: "Backup",
  security: "Security",
  sync_clock: "Sync clock",
  resize_popup_page: "Preferences",
  private_sync: "Cloudflare sync",
  feedback: "Feedback",
  translate: "Translate",
  source: "Source",
  about: "About",
};

describe("MenuPage", () => {
  it("shows only operation and settings entries", () => {
    const wrapper = mount(MenuPage, { localVue });
    const entries = wrapper
      .findAll("#menuBody p[title]")
      .wrappers.map((entry) => entry.attributes("title"));

    assert.deepEqual(entries, [
      "Advisor",
      "Permissions",
      "Backup",
      "Cloudflare sync",
      "Security",
      "Sync clock",
      "Preferences",
    ]);
    assert.deepEqual(
      wrapper
        .findAll("#menuBody a")
        .wrappers.map((entry) => entry.attributes("href")),
      ["permissions.html"]
    );
    assert.isFalse(wrapper.find("#version").exists());
    wrapper.destroy();
  });

  it("opens the preferences panel from the menu", async () => {
    const view = new CurrentView().getModule();
    const store = new Vuex.Store({
      modules: {
        currentView: view,
        accounts: {
          namespaced: true,
          getters: { currentlyEncrypted: () => false },
        },
        style: {
          namespaced: true,
          mutations: { showInfo: () => undefined },
        },
      },
    });
    const wrapper = mount(MenuPage, { localVue, store });

    await wrapper.find('[title="Preferences"]').trigger("click");

    assert.equal(view.state.info, "PreferencesPage");
    wrapper.destroy();
  });

  it("opens Cloudflare sync in a settings tab", async () => {
    const tabsCreate = sinon
      .stub(chrome.tabs, "create")
      .resolves({} as chrome.tabs.Tab);
    const wrapper = mount(MenuPage, { localVue });

    await wrapper.find('[title="Cloudflare sync"]').trigger("click");

    assert.isTrue(tabsCreate.calledOnce);
    assert.equal(
      tabsCreate.firstCall.args[0]?.url,
      chrome.runtime.getURL("view/options.html")
    );
    tabsCreate.restore();
    wrapper.destroy();
  });
});
