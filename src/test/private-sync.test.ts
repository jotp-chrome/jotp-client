import { expect } from "chai";
import {
  decryptSharedConnection,
  encryptSharedConnection,
} from "../models/private-sync-chrome";
import {
  newSyncKey,
  PrivateSyncError,
  protectCredentials,
  SyncCipher,
  unprotectCredentials,
  VaultItem,
} from "../models/private-sync-protocol";

describe("Private sync encryption", () => {
  const item: VaultItem = {
    id: "test-entry",
    entry: {
      account: "synthetic@example.test",
      issuer: "Test issuer",
      secret: "JBSWY3DPEHPK3PXP",
      type: "hotp",
      algorithm: "SHA1",
      digits: 6,
      period: 30,
      counter: 18,
      pinned: false,
    },
  };

  it("shares record IDs across devices while encrypting each revision with a new IV", async () => {
    const secret = newSyncKey();
    const first = await SyncCipher.derive(secret);
    const second = await SyncCipher.derive(secret);
    const id = await first.wireId(item.id);
    expect(await second.wireId(item.id)).to.equal(id);
    expect(id).to.not.include(item.id);
    const payload = await first.encrypt(id, item);
    expect(payload).to.not.include("JBSWY3DPEHPK3PXP");
    expect(await first.encrypt(id, item)).to.not.equal(payload);
    expect(await second.decrypt({ id, payload, revision: 1 })).to.deep.equal(
      item
    );
  });

  it("authenticates deletion records against their entry ID", async () => {
    const cipher = await SyncCipher.derive(newSyncKey());
    const id = await cipher.wireId(item.id);
    const payload = await cipher.encrypt(id, { id: item.id, entry: null });
    expect(await cipher.decrypt({ id, payload, revision: 1 })).to.deep.equal({
      id: item.id,
      entry: null,
    });
    const wrongId = await cipher.wireId("different-entry");
    const result = await cipher
      .decrypt({ id: wrongId, payload, revision: 1 })
      .catch((error) => error);
    expect(result).to.be.instanceOf(PrivateSyncError);
  });

  it("requires the local vault key to recover stored sync credentials", async () => {
    const credentials = JSON.stringify({
      token: newSyncKey(),
      key: newSyncKey(),
    });
    const passphrase = "synthetic-local-unlock";
    const context = "https://vault.example.test\nlocal-key-id";
    const protectedValue = await protectCredentials(
      passphrase,
      credentials,
      context
    );
    expect(protectedValue).to.not.include(credentials);
    expect(
      await unprotectCredentials(passphrase, protectedValue, context)
    ).to.equal(credentials);
    const result = await unprotectCredentials(
      "wrong",
      protectedValue,
      context
    ).then(
      () => false,
      () => true
    );
    expect(result).to.equal(true);
  });

  it("shares encrypted Worker credentials with another Chrome profile", async () => {
    const config = {
      endpoint: "https://jotp-sync.example.test",
      token: newSyncKey(),
      encryptionKey: newSyncKey(),
      automatic: false,
    };
    const passphrase = "test-only connection passphrase";
    const connection = await encryptSharedConnection(config, passphrase);
    expect(connection.endpoint).to.equal(config.endpoint);
    expect(JSON.stringify(connection)).to.not.include(config.token);
    expect(JSON.stringify(connection)).to.not.include(config.encryptionKey);
    expect(JSON.stringify(connection)).to.not.include(passphrase);
    expect(
      await decryptSharedConnection(connection, passphrase, true)
    ).to.deep.equal({
      ...config,
      automatic: true,
    });
    for (const [profile, password] of [
      [connection, "incorrect connection passphrase"],
      [
        { ...connection, endpoint: "https://different.example.test" },
        passphrase,
      ],
    ] as const) {
      const result = await decryptSharedConnection(
        profile,
        password,
        true
      ).catch((error) => error);
      expect(result).to.be.instanceOf(PrivateSyncError);
      expect(result.code).to.equal("chrome_unlock");
    }
  });
});
