# Drive Sync

A small Mac menu bar app. It copies local folders to Google Drive and keeps them up to date.

- The app watches each folder. When you add, change or delete a file, the app syncs it in a few seconds.
- Sync goes one way: from the Mac to Google Drive. Changes on Drive do not come back to the Mac.
- When you delete a local file, the app moves the Drive copy to the Drive trash. Google keeps it there for 30 days.
- All folders go into one folder on Drive, named "Drive Sync".
- The app can see only the files that it made. It cannot see the rest of your Drive.
- The app is less than 1 MB and needs macOS 13 or later. It has no third-party libraries.

## Menu bar icon

The cloud stays the same. The mark in its middle shows the state.

| Mark | State |
|---|---|
| Up arrow (moving) | Syncing |
| Check mark | Up to date |
| Cross | A sync failed, or a folder is missing |
| Pause bars | All folders are paused |
| Slash | Not set up |

## Build

You need macOS 13 or later and the Xcode Command Line Tools (Swift 5.9 or later).

1. Clone this repository and open a terminal in its folder.
2. Run `sh scripts/build.sh --install`.
3. Open `/Applications/DriveSync.app`. A cloud icon shows in the menu bar.

There is no prebuilt download yet. Each user makes their own Google OAuth client (see below), so no Google credentials ship with the app.

Without `--install`, the script puts the app in `build/DriveSync.app`.

## Make a Google OAuth client (once)

The app needs its own OAuth client from Google. This takes about 5 minutes.

1. Open <https://console.cloud.google.com/> and make a new project.
2. Go to **APIs & Services → Library**. Find **Google Drive API** and select **Enable**.
3. Go to **APIs & Services → OAuth consent screen** (in new consoles: **Google Auth Platform**).
   1. Select **External** as the user type.
   2. Type an app name, for example "Drive Sync", and your email.
   3. Add the scope `https://www.googleapis.com/auth/drive.file`.
   4. Set the publishing status to **In production**. If it stays in "Testing", Google signs you out every 7 days.
4. Go to **Credentials → Create credentials → OAuth client ID**.
   1. Select **Desktop app** as the type.
   2. Copy the client ID and the client secret.

When you sign in, Google can show "Google hasn't verified this app". This is normal for your own client. Select **Advanced → Go to Drive Sync**.

## Set up the app

1. Select the cloud icon, then **1. Set Google Client…**. Paste the client ID and the secret.
2. Select **2. Sign In with Google…**. Sign in in the browser, then go back to the app.
3. Select **3. Add Folder…** and choose a folder.

Add more folders with **Add Folder…**. Each folder has a submenu: open it, open it on Drive, sync now, pause, or remove it.
When you remove a folder, the app stops syncing it. The app deletes nothing, on the Mac or on Drive.

## Rules

- The app skips hidden files, for example `.DS_Store`, and symbolic links.
- A folder cannot be inside a folder that is already on the list, and it cannot hold one.
- If a folder is missing (for example, its disk is not connected), the app stops that folder. It does not delete anything on Drive.
- The app also syncs every 10 minutes, after the Mac wakes, and when the network comes back.

## Technical notes

- Sources are in `Sources/DriveSync/`. There are no third-party libraries.
- Sign-in uses OAuth 2.0 with a loopback redirect and PKCE. The client and the refresh token are stored in the login Keychain.
- Sync state is stored as JSON in `~/Library/Application Support/DriveSync/`, one file for each folder.
- The folder list is stored in the app's user defaults (`dev.omuk.drivesync`).
- A rename is a delete (to the Drive trash) plus a new upload.
- The build signs the app with your "Apple Development" certificate, so the Keychain trusts each new build. To use another certificate, set `SIGN_IDENTITY`. If no certificate is found, the build signs ad hoc, and macOS asks for Keychain access again after each rebuild.
- `scripts/check-tokens.sh` fails the build when a colour, font, size or symbol literal appears outside `Tokens.swift`.
- The menu design is in `design/menubar.html`. The app icon and the menu bar icon states are in `design/app-icon.html`.
- `scripts/make-icon.sh` renders `design/app-icon.html` to `Resources/AppIcon.icns` with headless Google Chrome.

## Licence and credits

- Drive Sync is released under the MIT licence. See `LICENSE`.
- The cloud and arrow icon is based on `cloud-upload` from [Lucide](https://lucide.dev) (ISC licence, copyright Lucide Contributors).
- Drive Sync is not made by, affiliated with, or endorsed by Google. Google Drive is a trademark of Google LLC.
