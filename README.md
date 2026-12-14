# Remove Audio for macOS

A native Mac app project that removes audio from `.mov` and `.mp4` videos using AVFoundation. It searches the selected source folder recursively, keeps each original filename, mirrors the folder structure at the destination, and skips outputs that already exist.

## Open and run

1. Open `RemoveAudio.xcodeproj` in Xcode on a Mac.
2. Select the `RemoveAudio` scheme and choose **My Mac** as the run destination.
3. If Xcode requests a signing team, choose your Apple development team under **Signing & Capabilities**.
4. Build and run. In the app, choose a source folder and a destination folder, then click **START**.

The app uses the folder picker and security-scoped access to the locations you choose. Keep the app open while videos export. It uses AVFoundation's passthrough export when supported, avoiding video re-encoding while omitting audio tracks.

This project was prepared on Windows and has not been built or run in Xcode. Building and signing the Mac app require macOS with Xcode.

## Apple documentation

- [AVAssetExportSession](https://developer.apple.com/documentation/avfoundation/avassetexportsession)
- [Configuring your app icon](https://developer.apple.com/documentation/xcode/configuring-your-app-icon)
## Build with GitHub Actions

A GitHub Actions workflow is included at `.github/workflows/build-macos.yml`. Upload the contents of this project folder to a GitHub repository, then run **Build macOS app** from the repository's **Actions** tab (or push to the `main` or `master` branch). Download the `RemoveAudio-macOS` artifact from the completed workflow run.

The workflow creates an ad-hoc signed `.app` for personal testing. macOS may still require Control-click > **Open** the first time. Public distribution requires Developer ID signing and notarization.