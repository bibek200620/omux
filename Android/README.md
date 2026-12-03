# Omux for Android

The Android companion connects to a Mac running Omux. It lists available terminal sessions and lets you send commands or answer prompts.

## Build and install

Install JDK 17 or later, Android SDK Platform 36, and Android SDK Platform-Tools. Set `ANDROID_HOME` or configure the SDK path in `Android/local.properties` through Android Studio. On macOS, the default SDK location is usually `$HOME/Library/Android/sdk`.

Run these commands from the `Android` directory.

```sh
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Use Android 8.0 or later. If more than one device is connected, run `adb devices` and select the intended device with `adb -s <serial>`.

On the Mac, enable **Mobile Access**. In Android, choose **Add Device** and scan the QR code or paste the pairing link. For account discovery, sign in to the same Omnix account on both devices. See [pairing and access away from home](../docs/user-guide.md#connect-using-your-omnix-account).
