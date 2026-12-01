<div align="center">

# Shift

**A native, local-first macOS menu bar file converter.**

[![macOS 27+](https://img.shields.io/badge/macOS-27%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/atishay567/Shift)
[![Apple Silicon & Intel](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-555555?style=for-the-badge)](https://github.com/atishay567/Shift)
[![100% On-Device](https://img.shields.io/badge/Privacy-100%25%20On--Device-2ea44f?style=for-the-badge)](https://github.com/atishay567/Shift)

[**⬇ Download Shift.dmg**](https://github.com/atishay567/Shift/raw/main/dist/Shift.dmg)

</div>

---

Shift lives quietly in your menu bar (`LSUIElement`, no Dock icon) and converts images, audio, PDFs, and video **entirely on your Mac**. Files are never uploaded to a server.

## ✨ Features & Supported Formats

| Category | Capabilities |
| :--- | :--- |
| 🖼️ **Images** | Convert between **JPEG**, **PNG**, **HEIC**, **TIFF**, and **WebP**; resize dimensions; strip EXIF/metadata; target a specific output file size. |
| 🎵 **Audio** | Convert to **M4A**, **WAV**, **AIFF**, or **CAF** (**MP3** also supported when `ffmpeg` is bundled); configure bitrate and target file size. |
| 📄 **PDF** | Export PDF pages as images, merge multiple PDFs into one, and compress PDFs. |
| 🎬 **Video** | Export video to **MP4** with target-size support. |
| 📏 **Smart Size Guidance** | Live target-size estimation helps pick the right quality, bitrate, or compression preset before converting. |
| 🧲 **Floating Drop Card** | Dragging a compatible file reveals a compact floating drop card. Hold **Option (`⌥`)** to summon it at your cursor, and press **Esc** to dismiss. |
| ⚙️ **Native Settings** | 4-tab settings window (**General**, **Drop Card**, **Conversion**, **About**) with Launch at Login, completion sound & haptics, drop card placement/auto-close, output folder bookmark, filename suffixes, quality/compression defaults, and Reset. |

## 💻 Requirements

- **macOS 27** or later
- **Apple Silicon** or **Intel** Mac

## 📦 Installation

### Option 1: Direct Download (`.dmg`)

1. [**Download `Shift.dmg`**](https://github.com/atishay567/Shift/raw/main/dist/Shift.dmg)
2. Open `Shift.dmg` and drag **Shift.app** into the **Applications** folder.
3. Launch **Shift** from Applications — its icon will appear in your menu bar.

> [!NOTE]
> If macOS shows a warning that Shift is from an unidentified developer, **Control-click** `Shift.app` in Applications, choose **Open**, and confirm.

### Option 2: Build from Source

1. Clone the repository and open [`Shift.xcodeproj`](Shift.xcodeproj) in Xcode:
   ```sh
   git clone https://github.com/atishay567/Shift.git
   cd Shift
   open Shift.xcodeproj
   ```
2. Select the **Shift** scheme and **My Mac** destination, then choose **Product → Build** (or **Run**).

To build a Release binary from the command line:

```sh
xcodebuild -project Shift.xcodeproj -scheme Shift -configuration Release build
```

## 🔒 Privacy

All conversions happen locally on your Mac using native macOS frameworks and App Sandbox. Shift only accesses files you explicitly drop or select, plus an output folder if you grant access in Settings.
