# Changelog

All notable changes to Drive Sync are listed here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

Before you tag a release, rename "Unreleased" to the version and the date, for example `## [0.1.0] - 2026-12-20`.
The release workflow copies that section into the release notes.

## [Unreleased]

## [0.1.0] - 2026-12-13

First public version.

### Added

- Menu bar app that copies local folders to Google Drive, one way, from the Mac to Drive.
- Syncs a few seconds after a file or a folder changes, and every 10 minutes, after the Mac wakes and when the network comes back.
- Many folders. Each folder has its own submenu: open it, open it on Drive, sync now, pause, resume, remove.
- All folders go into one Drive folder named "Drive Sync".
- Local deletes move the Drive copy to the Drive trash.
- A missing folder (for example, a disk that is not connected) stops only that folder and deletes nothing on Drive.
- Sign-in with your own Google OAuth client. The app asks only for the `drive.file` scope. Tokens are kept in the Keychain.
- Menu bar icon that shows the state: syncing, up to date, failed, paused, not set up.
- Launch at Login.
- Universal app for Apple silicon and Intel, macOS 13 or later.
