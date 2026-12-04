export async function getSiteName() {
  const query = new URLSearchParams(document.location.search);
  const urlFromQuery = query.get("url");
  const tab = urlFromQuery ? undefined : await getCurrentTab();
  const title =
    (urlFromQuery ? query.get("title") : tab?.title)
      ?.replace(/[^a-z0-9]/gi, "")
      .toLowerCase() ?? null;
  const hostname = websiteHostname(urlFromQuery || tab?.url);
  if (!hostname) return [title, null, null];

  // try to parse name from hostname
  // i.e. hostname is www.example.com
  // name should be example
  let nameFromDomain = "";

  // ip address
  if (/^\d+\.\d+\.\d+\.\d+$/.test(hostname) || hostname.startsWith("[")) {
    return [title, hostname, hostname];
  }

  // local network
  if (hostname.indexOf(".") === -1) {
    nameFromDomain = hostname;
  }

  const hostLevelUnits = hostname.split(".");

  if (hostLevelUnits.length === 2) {
    nameFromDomain = hostLevelUnits[0];
  }

  // www.example.com
  // example.com.cn
  if (hostLevelUnits.length > 2) {
    // example.com.cn
    if (
      hostLevelUnits[hostLevelUnits.length - 1].length === 2 &&
      ["com", "net", "org", "edu", "gov", "co"].indexOf(
        hostLevelUnits[hostLevelUnits.length - 2]
      ) !== -1
    ) {
      nameFromDomain = hostLevelUnits[hostLevelUnits.length - 3];
    } else {
      // www.example.com
      nameFromDomain = hostLevelUnits[hostLevelUnits.length - 2];
    }
  }

  nameFromDomain = nameFromDomain.replace(/-/g, "").toLowerCase();

  return [title, nameFromDomain, hostname];
}

function websiteHostname(value: string | undefined | null) {
  if (!value) return null;
  try {
    const url = new URL(value);
    if (
      (url.protocol !== "https:" && url.protocol !== "http:") ||
      url.username ||
      url.password
    ) {
      return null;
    }
    return url.hostname.replace(/\.$/, "");
  } catch {
    return null;
  }
}

function issuerHostname(value: string, explicit: boolean) {
  if (/^https?:\/\//i.test(value)) return websiteHostname(value);
  if (
    !value ||
    /[\s/@\\?#]/.test(value) ||
    (!explicit && !value.includes(".") && !value.startsWith("["))
  ) {
    return null;
  }
  return websiteHostname("https://" + value);
}

export function getMatchedEntries(
  siteName: Array<string | null>,
  entries: OTPEntryInterface[]
) {
  if (siteName.length < 2) {
    return false;
  }

  const matched = [];

  for (const entry of entries) {
    if (isMatchedEntry(siteName, entry)) {
      matched.push(entry);
    }
  }

  return matched;
}

export function getMatchedEntriesHash(
  siteName: Array<string | null>,
  entries: Pick<OTPEntryInterface, "issuer" | "hash">[]
) {
  const [, siteNameFromHost, hostname] = siteName;
  if (!hostname) return [];

  return entries
    .filter(({ issuer }) => {
      const value = issuer.trim();
      // A configured domain takes precedence over a guess based on the name.
      const separator =
        /^https?:\/\//i.test(value) || value.startsWith("[")
          ? -1
          : value.indexOf("::");
      const explicit = separator >= 0;
      const domain = issuerHostname(
        explicit ? value.slice(separator + 2).trim() : value,
        explicit
      );
      if (domain || explicit) {
        return (
          !!domain && (hostname === domain || hostname.endsWith("." + domain))
        );
      }
      const name = value.replace(/[^a-z0-9]/gi, "").toLowerCase();
      return !!name && name === siteNameFromHost;
    })
    .map(({ hash }) => hash);
}

function isMatchedEntry(
  siteName: Array<string | null>,
  entry: OTPEntryInterface
) {
  if (!entry.issuer) {
    return false;
  }

  const issuerHostMatches = entry.issuer.split("::");
  const issuer = issuerHostMatches[0].replace(/[^0-9a-z]/gi, "").toLowerCase();

  if (!issuer) {
    return false;
  }

  const siteTitle = siteName[0] || "";
  const siteNameFromHost = siteName[1] || "";
  const siteHost = siteName[2] || "";

  if (issuerHostMatches.length > 1) {
    if (siteHost && siteHost.indexOf(issuerHostMatches[1]) !== -1) {
      return true;
    }
  }
  // site title should be more detailed
  // so we use siteTitle.indexOf(issuer)
  if (siteTitle && siteTitle.indexOf(issuer) !== -1) {
    return true;
  }

  if (siteNameFromHost && issuer.indexOf(siteNameFromHost) !== -1) {
    return true;
  }

  return false;
}

export async function getCurrentTab() {
  const currentWindow = await chrome.windows.getCurrent();
  const queryOptions = { active: true, windowId: currentWindow.id };
  // `tab` will either be a `tabs.Tab` instance or `undefined`.
  const [tab] = await chrome.tabs.query(queryOptions);
  return tab;
}

interface TabWithIdAndURL extends chrome.tabs.Tab {
  id: number;
  url: string;
}

export function okToInjectContentScript(
  tab: chrome.tabs.Tab
): tab is TabWithIdAndURL {
  return (
    tab.id !== undefined &&
    tab.url !== undefined &&
    (tab.url.startsWith("https://") ||
      tab.url.startsWith("http://") ||
      tab.url.startsWith("file://"))
  );
}
