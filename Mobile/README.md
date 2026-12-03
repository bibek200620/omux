# Omux for iPhone

The iPhone companion connects to a Mac running Omux so you can view terminal output and send input.

## Build and run

1. Open [OmuxMobile.xcodeproj](OmuxMobile.xcodeproj) in Xcode 26 or later.
2. Select the **OmuxMobile** scheme and choose your team in **Signing & Capabilities**.
3. Select an iPhone running iOS 17 or later and use **Product → Run**.
4. Enable **Mobile Access** on the Mac. Pair using the QR code or pairing link, or sign in to the same Omnix account on both devices.

If Xcode requires a different bundle identifier for your team, check the project’s URL scheme before testing account sign-in. The configured OAuth redirect must match the callback scheme used by the app.

[Mobile access guide](../docs/user-guide.md#connect-using-your-omnix-account) · [Android companion](../Android/README.md)
