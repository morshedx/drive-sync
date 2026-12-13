<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Drive Sync icon">
</p>

<h1 align="center">Drive Sync</h1>

<p align="center">
  A tiny Mac menu bar app that keeps your folders backed up to Google Drive.<br>
  Less than 2 MB, no background services, no third-party libraries.
</p>

<p align="center">
  <a href="https://github.com/morshedx/drive-sync/releases/latest"><b>Download for Mac</b></a>
</p>

<p align="center">
  <a href="https://github.com/morshedx/drive-sync/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/morshedx/drive-sync?label=release"></a>
  <img alt="macOS 13 or later" src="https://img.shields.io/badge/macOS-13%2B-informational">
  <img alt="Apple silicon and Intel" src="https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-informational">
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-informational"></a>
</p>

---

**Drive Sync is a lightweight Google Drive sync app for Mac.** It watches the folders you choose
and backs them up to Google Drive automatically: a new, changed or deleted file reaches Drive within seconds.
It is free and open source, written in Swift and AppKit, and runs on Apple silicon and Intel Macs with macOS 13 or later.

## Why

The official Google Drive app for Mac is about 140 MB and syncs your whole Drive.
Drive Sync does one job: it copies the folders you choose to Google Drive, and it keeps the copy up to date.
It lives in the menu bar and uses almost no CPU or battery when nothing changes.

## A lightweight alternative to Google Drive for desktop

Drive Sync is for people who only want a few Mac folders backed up to Google Drive, for example
Documents, a projects folder or an external disk, without the full Google Drive for desktop app,
a paid client such as Insync, or a command-line tool such as rclone.

| | Drive Sync | Google Drive for desktop |
|---|---|---|
| App size | Less than 2 MB | About 140 MB |
| What it syncs | Only the folders you choose | Your whole Drive, or chosen folders |
| Direction | One way: Mac → Drive | Two ways |
| Access to your Drive | Only the files it made (`drive.file`) | All of your Drive |
| Runs as | One menu bar app | An app with background services and a file system extension |
| Source code | Open source (MIT) | Closed |

Choose Google Drive for desktop if you need two-way sync, files on demand, or shared drives.

## Features

- **Automatic.** The app watches each folder. When you add, change or delete a file or a folder, it syncs within a few seconds.
- **Many folders.** Add as many folders as you like. Pause, resume or remove each one from the menu.
- **One tidy place on Drive.** Every folder goes into one Drive folder named **Drive Sync**.
- **Safe deletes.** When you delete a local file, the Drive copy goes to the Drive trash. Google keeps it there for 30 days.
- **Safe when a disk is missing.** If a folder disappears (for example, an external disk is not connected), the app stops that folder and deletes nothing on Drive.
- **Narrow access.** The app can see only the files that it made. It cannot read the rest of your Drive.
- **Status at a glance.** The menu bar icon shows the state of all folders.

## Menu bar icon

The cloud stays the same. The mark in its middle shows the state.

<p align="center"><img src="docs/states.png" width="760" alt="Menu bar icon states: syncing, up to date, sync failed, paused, not set up"></p>

| Mark | State |
|---|---|
| Up arrow (moving) | Syncing |
| Check mark | Up to date |
| Cross | A sync failed, or a folder is missing |
| Pause bars | All folders are paused |
| Slash | Not set up |

## Requirements

- macOS 13 Ventura or later, on Apple silicon or Intel.
- A Google account.
- A Google Cloud OAuth client of your own (free, about 5 minutes; see [Set up](#set-up)).
  Drive Sync does not ship shared Google credentials, so your access stays under your own control.

## Install

1. Download the latest `DriveSync-<version>.zip` from [Releases](https://github.com/morshedx/drive-sync/releases/latest).
2. Open the zip and move **DriveSync.app** to the Applications folder.
3. Open the app.

Current releases are not notarized by Apple. The first time you open the app, macOS says that it cannot check the app for malicious software. To open it:

1. Open **System Settings → Privacy & Security**.
2. Scroll down and select **Open Anyway** next to DriveSync.
3. Confirm with your password or Touch ID.

You do this once. You can also run this command in Terminal:

```sh
xattr -dr com.apple.quarantine /Applications/DriveSync.app
```

Each release lists the SHA-256 checksum of its zip, so you can check the download.

## Set up

### 1. Make a Google OAuth client (once)

1. Open <https://console.cloud.google.com/> and select a project, or make a new one.
2. Open **APIs & Services → Library**, find **Google Drive API**, and select **Enable**.
3. Open **Google Auth Platform** (the OAuth consent screen).
   1. If it shows **Get started**, enter an app name and your email, select **External**, and finish the steps.
   2. Under **Data Access**, add the scope `https://www.googleapis.com/auth/drive.file`.
   3. Under **Audience**, select **Publish app**, so the status is **In production**.
      In "Testing", Google signs you out every 7 days.
4. Under **Clients**, select **Create client**, choose **Desktop app**, and select **Create**.
5. Copy the **Client ID** and the **Client secret**. Google may show the secret only once, so you can also select **Download JSON**.

### 2. Connect the app

1. Select the cloud icon in the menu bar, then **1. Set Google Client…**. Paste the client ID and the secret.
2. Select **2. Sign In with Google…** and sign in in your browser.
   Google shows "Google hasn't verified this app", because the client is your own. Select **Advanced → Go to (your app name)**.
3. Select **3. Add Folder…** and choose a folder.

The app starts to sync at once. Turn on **Launch at Login** in the menu to start it with your Mac.

## How sync works

| You do this on the Mac | Drive Sync does this on Drive |
|---|---|
| Add a file or a folder | Uploads it |
| Change a file | Uploads the new version |
| Delete a file or a folder | Moves the Drive copy to the Drive trash |
| Rename or move a file | Moves the old copy to the trash and uploads the file again |
| Remove a folder from Drive Sync | Nothing. The Drive copy stays. |

- Sync goes one way, from the Mac to Drive. Changes that you make on Drive do not come back to the Mac.
- The app skips hidden files (for example, `.DS_Store`) and symbolic links.
- A folder cannot be inside another folder on the list, and it cannot hold one. This stops double uploads.
- The app also syncs every 10 minutes, after the Mac wakes, and when the network comes back.

## Privacy and security

- **No server.** The app talks only to Google: `accounts.google.com`, `oauth2.googleapis.com` and `www.googleapis.com`.
- **No analytics, no tracking in the app.** (This README page has a view counter image. The app has none.)
- **Narrow scope.** The app asks only for `drive.file`. With it, the app can see and change only the files and folders it made.
- **Keychain.** The OAuth client and the sign-in token are stored in your login Keychain.
- **Sign out** in the menu revokes the token at Google and removes it from the Keychain.

## Limits

- One-way sync only (Mac → Drive).
- A rename is uploaded again. It is not a move on Drive.
- A large file is sent in one request. If the network drops, the upload starts again at the next sync.
- You cannot choose a different Drive folder. All folders go into **Drive Sync**.

## Build from source

You need macOS 13 or later and the Xcode Command Line Tools (Swift 5.9 or later).

```sh
git clone https://github.com/morshedx/drive-sync.git
cd drive-sync
sh scripts/build.sh --install   # builds build/DriveSync.app and copies it to /Applications
```

`scripts/build.sh` signs with your "Apple Development" certificate if you have one, so the Keychain keeps trusting the app after each rebuild.
Without a certificate it signs ad hoc, and macOS asks again for Keychain access after a rebuild.

| Variable | Effect |
|---|---|
| `UNIVERSAL=1` | Builds for Apple silicon and Intel |
| `VERSION=1.2.0` | Sets the version |
| `BUILD_NUMBER=42` | Sets the build number |
| `SIGN_IDENTITY="…"` | Signs with another certificate |

## Releases

The [Release workflow](.github/workflows/release.yml) builds a universal app and makes a draft release on GitHub.
Versions follow [Semantic Versioning](https://semver.org/). A published release becomes the **Latest** release, which the download links above use.

1. Test the release build: add, change, rename and delete files, disconnect a disk, sign out and in.
2. In [CHANGELOG.md](CHANGELOG.md), rename "Unreleased" to the version and the date, for example `## [0.1.0] - 2026-12-20`. Commit and push.
3. Push an annotated tag:
   ```sh
   git tag -a v0.1.0 -m "Drive Sync 0.1.0"
   git push origin v0.1.0
   ```
4. The workflow builds the app, makes `DriveSync-0.1.0.zip` and its SHA-256 file, and makes a **draft** release. The changelog section becomes the release notes.
5. Download the draft's zip in a fresh macOS user account. Check the SHA-256, open the app, set it up and sync a folder.
6. On GitHub, open the draft and select **Publish release**.

You can also start the workflow from the **Actions** tab with a version number.

**Notarization (optional).** With an Apple Developer Program membership, add these repository secrets. The same workflow then signs with Developer ID, notarizes and staples the app, and macOS opens it without a warning.

| Secret | Value |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | Your "Developer ID Application" certificate (`.p12`), base64 |
| `DEVELOPER_ID_P12_PASSWORD` | The password of the `.p12` file |
| `NOTARY_KEY_P8_BASE64` | An App Store Connect API key (`.p8`), base64 |
| `NOTARY_KEY_ID` | The key ID |
| `NOTARY_ISSUER_ID` | The issuer ID |

## Project layout

```
Sources/DriveSync/   the app (Swift, AppKit)
  SyncEngine.swift     one-way mirror of one folder
  DriveClient.swift    Google Drive v3: folders, resumable uploads, trash
  GoogleAuth.swift     OAuth 2.0 with PKCE and a loopback redirect
  FolderWatcher.swift  FSEvents
  AppController.swift  menu bar item and menu
  MenuBarIcon.swift    the menu bar icon and its states
  Tokens.swift         every UI colour, font, size and space
Resources/           Info.plist and the app icon
design/              menu mockup, app icon and icon states (HTML)
scripts/             build, icon and token-check scripts
```

`scripts/check-tokens.sh` runs on every build. It fails when a colour, font or size value appears outside `Tokens.swift`.

## Licence and credits

- Drive Sync is released under the [MIT licence](LICENSE).
- The cloud icon is based on `cloud-upload` from [Lucide](https://lucide.dev) (ISC licence, copyright Lucide Contributors).
- Drive Sync is not made by, affiliated with, or endorsed by Google. Google Drive is a trademark of Google LLC.

<img src="https://u.omuk.dev/p/cgnvajpiz" alt="" width="1" height="1">
