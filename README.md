# Shift

Shift is a native macOS menu-bar file converter. It runs locally on your Mac: files are converted on-device and are never uploaded to a server. Shift is an accessory app, so it lives in the menu bar without a Dock icon.

## Features

- **Images:** convert JPEG, PNG, HEIC, TIFF, and WebP; resize images; strip metadata; and aim for a target file size.
- **Audio:** convert to M4A, WAV, AIFF, or CAF; MP3 is also available when `ffmpeg` is bundled. Choose an audio bitrate and target size.
- **PDFs:** export PDF pages as images, merge PDFs, and compress PDFs.
- **Video:** export video as MP4, with target-size support.
- **Smart size guidance:** target-size estimates help select a suitable quality, bitrate, or compression setting before converting.
- **Fast drag-and-drop:** a compact floating drop card appears when you drag a compatible file. Hold **Option** to place it at the cursor, and press **Esc** to dismiss it.
- **Settings:** configure launch at login, completion sound and haptics, drop-card position and auto-close behavior, output-folder access, filename suffixes, and conversion defaults.

## Requirements

- macOS 27 or later
- Apple Silicon or Intel Mac

## Install from the disk image

1. Download `Shift.dmg` from the release or provided build.
2. Open the disk image.
3. Drag **Shift.app** to the **Applications** folder alias.
4. Launch Shift from Applications; its icon will appear in the menu bar.

If macOS warns that the app is from an unidentified developer, Control-click Shift, choose **Open**, then confirm. A signed and notarized release removes this prompt.

## Build from source

1. Clone this repository and open [Shift.xcodeproj](Shift.xcodeproj) in Xcode.
2. Select the **Shift** scheme and a **My Mac** destination.
3. Choose **Product → Build** (or run the app).

For a command-line Release build:

```sh
xcodebuild -project Shift.xcodeproj -scheme Shift -configuration Release build
```

The project uses App Sandbox and native macOS frameworks only. To distribute outside your development machine, configure a signing team and notarize the resulting app and disk image.

## Privacy

Conversions happen locally. Shift only accesses files you explicitly drop or select, plus an output folder when you configure one.
