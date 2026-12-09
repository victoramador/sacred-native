# Sacred Native saves on Google Drive

## Connect and play

1. Open **Game → Google Drive → Connect Google Drive** in the Windows and Android launchers.
2. Sign in to the same account on both devices. The launcher creates **My Drive → Sacred Native → Guardados**. Slot versions appear as `GAME01 - vN - hash.PAK` or `HERO00 - vN - hash.PAX`.
3. Save in-game and exit to the launcher. Wait for the sync message before playing on the other device. The launcher also syncs before opening the game. Use **Sync now** whenever the game is closed.

Sync covers campaign saves (`GAME##.PAK`), quicksave/auxiliary slot files (`SAVE##.PAK`, `GAMEF#.PAK` when present), and exported heroes (`HERO##.PAX`). On Android the game writes `profile/SAVE`; older builds only prepared `profile/save`, so the launcher now moves legacy files into `SAVE` and removes the old folder. Each player supplies their own compatible installation. Saves use your Google Drive storage. The integration uses the standard Drive API tier, which is free within its quotas. [Google Drive API quotas](https://developers.google.com/workspace/drive/api/guides/quotas)

If both devices change the same slot before syncing, the launcher keeps both versions and leaves the local save in its slot. On Android, run **Sync now**, then choose **Resolve save conflicts** and select the slot and version you want to continue. The other versions remain available in Drive and in the protected backups. Sync again in the updated Windows launcher to receive your selection. Use **Open save backups** on Windows or **Export save backups** on Android to retrieve alternatives.

When upgrading from 0.13, click **Connect Google Drive** again to grant access to the visible folder. Saves already downloaded to a device can be uploaded to the new folder. Use version 0.13 to download any saves that exist only in its hidden storage before upgrading. Start with the device that has the save you want to continue.

Use **Disconnect Google Drive** to stop sync in the launcher. You can revoke the grant in your Google account. [Third-party connections](https://myaccount.google.com/connections)

## Required configuration for every build

Configure Drive for every new launcher, including QA, local test builds and public releases. Register the desktop, Android and iOS clients in the same Google Cloud project, enable the Drive API, and use the `https://www.googleapis.com/auth/drive.file` scope. Register each Android package and signing SHA-1 combination as its own Android OAuth client. Register the iOS client for the app's bundle identifier. To allow Google accounts outside the test list, complete the branding setup and publish the OAuth app. [OAuth clients](https://developers.google.com/workspace/guides/create-credentials) · [Android authorization](https://developer.android.com/identity/authorization) · [OAuth publication](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)

- **Windows.** Use the established Desktop OAuth client JSON. Place it in `build/drive-config/oauth-desktop.json`, set `SACRED_WINDOWS_DRIVE_DESKTOP_CONFIG` to its path, or pass `-DriveDesktopConfig`. The launcher build fails if no valid client is supplied.
- **Android.** Record the SHA-1 fingerprints verified in Google Cloud in `build/drive-config/android-registrations.json`. The JSON object maps each package to an array of 40 hexadecimal digits per certificate, with no colons. Pass `-DriveAndroidConfig` or set `SACRED_ANDROID_DRIVE_CONFIG` for another location. Gradle requires a registration for the package, and both signing paths check the real APK signature against it before publishing an output.
- **iPhone.** Supply the established iOS OAuth client ID using `SACRED_IOS_GOOGLE_CLIENT_ID` in CMake, the environment or the GitHub Actions repository variables. A local build may also read `build/drive-config/ios-client-id.txt`. CMake requires the client and generates the Google callback alongside the invitation scheme.

Keep configuration inputs in the ignored `build/drive-config` directory or the build environment. Keep user tokens and signing keys out of GitHub. Verify the signed package with the intended Google account by linking Drive and syncing a test save before releasing a new package or changing signing keys. The build checks catch missing client configuration and Android signing mismatches. The device check verifies the OAuth registration, account access and Drive permissions.
