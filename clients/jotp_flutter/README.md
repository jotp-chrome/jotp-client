# JOTP for iOS and macOS

This Flutter project shares its vault implementation across iOS and macOS. It supports TOTP, HOTP, Steam, Battle.net, hexadecimal OTP and the SHA and GOST algorithms used by JOTP.

Open **Cloudflare 同步** and enter the JOTP Worker’s HTTPS address, its service token and the encryption key used in the Chrome extension. Enter the same values on each device. The production Worker source lives in the private [jotp-worker repository](https://github.com/jotp-chrome/jotp-worker).

When automatic sync is enabled, JOTP checks for changes at launch, when the app returns to the foreground and after saved local edits. Use the sync button to refresh immediately. Simultaneous edits to the same entry need a choice in **处理冲突**. The vault file is encrypted on this device using a key in the Apple Keychain.

## 扫码配置

连接 Cloudflare 同步后，打开「Cloudflare 同步」会看到「显示配置二维码」。二维码包含 Worker 地址、服务令牌和加密密钥，可直接用另一台设备的 JOTP「扫码导入配置」读取并填入连接表单。

二维码等同于完整同步凭据，不要截图或转发给其他人。

## Build and test

```sh
flutter pub get
flutter analyze
flutter test
flutter build macos --debug
flutter build ios --simulator --debug
```

Use Xcode signing for installation on a physical iPhone. Both platforms use the bundle identifier `com.jancee.jotp`.

Build the iOS client with Xcode 27.1 or newer for the iPhone Duo toolbar and fold-aware layout.

The macOS client shares the account and verification-code layout with iOS. It adapts to the window width and puts window actions in the native toolbar. Press Command-F to search accounts.
