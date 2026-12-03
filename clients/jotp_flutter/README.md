# JOTP for iOS and macOS

This Flutter project shares one interface and vault implementation across iOS and macOS. It supports TOTP, HOTP, Steam, Battle.net, hexadecimal OTP and the SHA and GOST algorithms used by JOTP.

Open **Cloudflare 同步** and enter the JOTP Worker’s HTTPS address, its service token and the encryption key used in the Chrome extension. Enter the same values on each device. The production Worker source lives in the private [jotp-sync repository](https://github.com/jancee/jotp-sync).

When automatic sync is enabled, JOTP checks for changes at launch, when the app returns to the foreground and after saved local edits. Use the sync button to refresh immediately. Simultaneous edits to the same entry need a choice in **处理冲突**. The vault file is encrypted on this device using a key in the Apple Keychain.

## Build and test

```sh
flutter pub get
flutter analyze
flutter test
flutter build macos --debug
flutter build ios --simulator --debug
```

Use Xcode signing for installation on a physical iPhone. Both platforms use the bundle identifier `com.jancee.jotp`.
