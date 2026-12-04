import { expect } from "chai";
import { getMatchedEntriesHash } from "../utils";

describe("Popup website filter", () => {
  const entries = [
    { hash: "name", issuer: "Example" },
    { hash: "domain", issuer: "example.com" },
    { hash: "binding", issuer: "Example::login.company.test" },
    { hash: "similar", issuer: "Example Plus" },
    { hash: "unnamed", issuer: "" },
  ];

  it("matches a service name and a domain on the same website", () => {
    expect(
      getMatchedEntriesHash(["", "example", "www.example.com"], entries)
    ).to.deep.equal(["name", "domain"]);
  });

  it("uses a configured website even when the service name differs", () => {
    expect(
      getMatchedEntriesHash(["", "company", "login.company.test"], entries)
    ).to.deep.equal(["binding"]);
  });

  it("ignores page titles and lookalike domains", () => {
    for (const host of [
      "fakeexample.com",
      "example.com.unrelated.test",
      "fakelogin.company.test",
    ]) {
      expect(
        getMatchedEntriesHash(["examplesignin", "unrelated", host], entries)
      ).to.deep.equal([]);
    }
  });

  it("leaves all entries accessible when the current hostname is unavailable", () => {
    expect(
      getMatchedEntriesHash(["examplesignin", null, null], entries)
    ).to.deep.equal([]);
  });
});
