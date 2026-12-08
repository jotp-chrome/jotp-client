# JOTP Privacy Policy

Updated December 3, 2026

JOTP is Jancee Wang’s Chrome extension for generating two-step verification codes. JOTP has no developer-operated backend, accounts, analytics or advertising.

## Verification data

JOTP processes the account labels, issuers, one-time-code secrets and settings you enter or import. It generates verification codes on your device and stores entries in local extension storage. You can set an extension password to encrypt saved entries.

In earlier versions, turning on Browser Data Sync transfers stored entries and settings through Chrome Sync to your other signed-in Chrome installations. When you upgrade from one of these versions, JOTP can copy existing entries and encryption metadata into local storage. Previously synced data can remain available to older versions through Chrome Sync.

JOTP can read a backup file that you select and create a backup file that you choose to download. Plain-text backup files contain the secrets used to generate codes. With an extension password set, JOTP also offers a password-protected backup.

If you configure Cloudflare sync, JOTP sends encrypted OTP records and the metadata needed to track their versions to the HTTPS Worker you choose. JOTP keeps the encryption key and service token in this browser’s extension storage. When you set an extension password, JOTP encrypts these credentials with local password protection. The sync encryption key encrypts and decrypts records on your device. Disconnecting removes the connection from this browser. Individual entry deletions are synchronized to the Worker when you sync.

If you choose to share your connection through Chrome Sync, Google Chrome Sync transfers the Worker address and an encrypted copy of the service token and encryption key. JOTP encrypts these fields on your device using the connection passphrase you enter. You can remove the shared connection configuration in JOTP’s Cloudflare sync settings. OTP changes travel through your chosen Worker.

## Website access

When you start a QR scan, JOTP captures the active browser tab and processes that image locally to read the selected code. With website filtering enabled, JOTP compares the current tab's domain with saved issuer labels in your browser. When you invoke autofill, JOTP inserts the matched one-time code into the active page. JOTP does not collect or retain a browsing history.

If you allow clock synchronization, JOTP makes an HTTPS request to Google to obtain the server time. The request does not include verification entries, secrets or codes.

## Controls and contact

You can remove entries in JOTP, disconnect the Worker, remove shared connection settings, adjust Chrome Sync in Chrome settings, and delete any downloaded backup files. JOTP does not sell user data, use it for advertising, or use it to determine creditworthiness. JOTP uses data solely to provide its authentication features and follows the Chrome Web Store Limited Use requirements.

For privacy questions, use the support contact on JOTP’s Chrome Web Store listing.
