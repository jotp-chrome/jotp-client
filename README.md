# JOTP

Project overview and usage guide: [jotp-chrome/jotp](https://github.com/jotp-chrome/jotp).

JOTP generates two-step verification codes in Chrome.

JOTP supports OTP generation, QR scanning, local backup files, password protection and Cloudflare sync.

## Cloudflare sync

JOTP syncs OTP entries through your own [Cloudflare Worker](https://github.com/jotp-chrome/jotp-worker). Open JOTP’s settings and select **Cloudflare sync**. On the first device, enter your Worker’s HTTPS address and service token, then generate a separate encryption key. The Worker source, deployment instructions and protocol notes live in the `jotp-worker` repository; this client repository does not carry a second copy.

In Chrome, choose a connection passphrase to share the connection through Chrome Sync. Chrome Sync transfers the Worker address along with an encrypted copy of the service token and encryption key. On another Chrome installation using the same extension ID and signed-in profile with extension sync enabled, open **Cloudflare sync**, enter the connection passphrase and grant access to the Worker. Automatic OTP sync resumes from the Worker.

An upgrade copies an existing Browser Data Sync vault to local storage once. Copies in the old storage area remain available for devices still running earlier builds. JOTP keeps new OTP data in local storage and transfers changes to the Worker as encrypted records. Browser preferences, display order and the JOTP unlock password stay on the device.

Automatic sync runs when Chrome starts, when JOTP or its settings open, when you unlock a protected vault, and after saved entry changes. While JOTP is connected, it also checks for changes every 60 seconds. Use **Sync now** to sync immediately. Unlock a password-protected JOTP vault before connecting it to Cloudflare sync. Sync pauses while this vault is locked. Changes to different entries sync independently. If two devices edit the same entry, review the conflict in Cloudflare sync and choose the version to keep.

## iOS and macOS

The [Flutter client](clients/jotp_flutter/README.md) uses the same Cloudflare Worker and encryption key as the browser extension. Both Apple apps generate codes locally and synchronize individual entries using the same vault protocol.

## Build Setup

```bash
npm ci
npm run chrome
```

Load the generated `chrome/` directory as an unpacked extension. Use `npm run chrome:store` for the production build with third-party license notices. The upload ZIP should contain the files inside `chrome/` with `manifest.json` at the root.

Note that Windows users should download a tool like [Git Bash](https://git-scm.com/download/win) or [Cygwin](http://cygwin.com/) to build.
