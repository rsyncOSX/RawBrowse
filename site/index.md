---
title: Home
nav_order: 1
---

# RawBrowse

RawBrowse is a fast, private photo browser for macOS. It shows RAW files, including Sony ARW and DNG, as well as JPEG, HEIC, TIFF and PNG, and helps you find and pick the best shots with AI that runs entirely on your Mac:

- **Browse** your home folder and disks straight from the sidebar, with thumbnails, a full-screen zoom view, EXIF data, focus points and histograms.
- **Search** your photos by describing them ("a heron landing on water") or find visually similar shots, using a local CLIP model.
- **Pick the sharpest frame** in a burst with Find Sharpest, which uses Meta's SAM 3 to find the subject and compare how sharp it is.
- **Edit RAW files** non-destructively with Apple's RAW 9 decoder and export to common formats.

RawBrowse never changes your original photos and never uploads them.

Its major and important basic functions are copied from RawCull; see [Based on RawCull](developers.md#based-on-rawcull).

[Download the latest release](https://github.com/rsyncOSX/RawBrowse/releases/latest){: .btn .btn-primary }
[View on GitHub](https://github.com/rsyncOSX/RawBrowse){: .btn }

## Requirements

- macOS 27 or later
- A Mac with Apple silicon (M-series)
- Xcode 27 and Swift 6 to build from source
- The AI features need their model downloaded once (see [AI models](guide/ai.md#ai-models)). Browsing, viewing and editing work without them.

## Getting started

1. Open RawBrowse. The sidebar shows two sections:
   - **Locations**: your home folder and every connected disk. Disks appear and disappear as you connect and eject them.
   - **Favorites**: folders you use often.
2. Click the arrow next to your home folder. The first time, RawBrowse asks for permission with a standard macOS Open panel that is already pointing at the folder. Click **Allow Access**. Do this once for Home and once for each disk; RawBrowse remembers the permission.
3. Click a folder to select it and open its subfolders; click its arrow to close them again. Each folder shows how many photos it contains. Select a folder to see its photos as thumbnails.
4. To keep a folder one click away, right-click it and choose **Add to Favorites**. Right-click a favorite to remove it.

There is no "open folder" step: everything starts from the sidebar.

## Next steps

- [User guide](guide/index.md): browsing, [supported RAW files](guide/raw-files.md), RAW 9 editing, AI features and keyboard shortcuts.
- [Screenshots](screenshots.md): what RawBrowse looks like.
- [What's new](whats-new.md): the changes in each version.
- [Privacy](privacy.md): the privacy policy, the sandbox and where data is stored.
- [Developers](developers.md): building from source, dependencies and project layout.
