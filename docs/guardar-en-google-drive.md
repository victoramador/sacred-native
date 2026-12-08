# Sacred Native saves on Google Drive

## Connect and play

1. Open **Game → Google Drive → Connect Google Drive** in the Windows and Android launchers.
2. Sign in to the same account on both devices. The launcher creates **My Drive → Sacred Native → Guardados**. Slot versions appear as `GAME01 - vN - hash.PAK` or `HERO00 - vN - hash.PAX`.
3. Save in-game and exit to the launcher. Wait for the sync message before playing on the other device. The launcher also syncs before opening the game. Use **Sync now** whenever the game is closed.

Sync covers campaign saves (`GAME##.PAK`), quicksave/auxiliary slot files (`SAVE##.PAK`, `GAMEF#.PAK` when present), and exported heroes (`HERO##.PAX`). On Android the game writes `profile/SAVE`; older builds only prepared `profile/save`, so the launcher now moves legacy files into `SAVE` and removes the old folder. Each player supplies their own compatible installation. Saves use your Google Drive storage. The integration uses the standard Drive API tier, which is free within its quotas. [Google Drive API quotas](https://developers.google.com/workspace/drive/api/guides/quotas)

If both devices change the same slot before syncing, the launcher keeps both versions and leaves the local save in its slot. On Android, run **Sync now**, then choose **Resolve save conflicts** and select the slot and version you want to continue. The other versions remain available in Drive and in the protected backups. Sync again in the updated Windows launcher to receive your selection. Use **Open save backups** on Windows or **Export save backups** on Android to retrieve alternatives.

When upgrading from 0.13, click **Connect Google Drive** again to grant access to the visible folder. Saves already downloaded to a device can be uploaded to the new folder. Use version 0.13 to download any saves that exist only in its hidden storage before upgrading. Start with the device that has the save you want to continue.

Use **Disconnect Google Drive** to stop sync in the launcher. You can revoke the grant in your Google account. [Third-party connections](https://myaccount.google.com/connections)

## Build a distribution with Drive support

The distributor configures Drive. Register **Desktop app** and **Android** clients in the same Google Cloud project, enable the Drive API, and use the `https://www.googleapis.com/auth/drive.file` scope. Register Android with the package identifier and the SHA-1 fingerprint of the build's signing certificate. To allow Google accounts outside the test list, complete the branding setup and publish the OAuth app. [OAuth clients](https://developers.google.com/workspace/guides/create-credentials) · [OAuth publication](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)

When packaging Windows, pass `-DriveDesktopConfig` with the desktop client JSON for that distribution. The executable embeds the native app configuration. Keep user tokens and signing keys outside the executable and the source ZIP.
