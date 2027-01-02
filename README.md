# RawBrowse

[![macOS 27](https://img.shields.io/badge/macOS-27-000000?logo=apple)](https://www.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](Licence.MD)

RawBrowse is a fast, private photo browser for macOS. It shows RAW files, including Sony ARW and DNG, as well as JPEG, HEIC, TIFF and PNG, and helps you find and pick the best shots with AI that runs entirely on your Mac:

- **Browse** your home folder and disks straight from the sidebar, with thumbnails, a full-screen zoom view, EXIF data, focus points and histograms.
- **Search** your photos by describing them ("a heron landing on water") or find visually similar shots, using a local CLIP model.
- **Pick the sharpest frame** in a burst with Find Sharpest, which uses Meta's SAM 3 to find the subject and compare how sharp it is.
- **Edit RAW files** non-destructively with Apple's RAW 9 decoder and export to common formats.

RawBrowse never changes your original photos and never uploads them.

**[Documentation](https://rsyncosx.github.io/RawBrowse/)** · **[Download the latest release](https://github.com/rsyncOSX/RawBrowse/releases/latest)**

## Requirements

- macOS 27 or later
- A Mac with Apple silicon (M-series)

## Documentation

- [Getting started](https://rsyncosx.github.io/RawBrowse/#getting-started)
- [User guide](https://rsyncosx.github.io/RawBrowse/guide/): [browsing and viewing](https://rsyncosx.github.io/RawBrowse/guide/browsing.html), [supported RAW files](https://rsyncosx.github.io/RawBrowse/guide/raw-files.html), [RAW 9 editing and export](https://rsyncosx.github.io/RawBrowse/guide/raw-9.html), [AI features](https://rsyncosx.github.io/RawBrowse/guide/ai.html), [keyboard shortcuts](https://rsyncosx.github.io/RawBrowse/guide/shortcuts.html)
- [Screenshots](https://rsyncosx.github.io/RawBrowse/screenshots.html)
- [What's new](https://rsyncosx.github.io/RawBrowse/whats-new.html)
- [Privacy](https://rsyncosx.github.io/RawBrowse/privacy.html): privacy policy, sandbox and where data is stored
- [Developers](https://rsyncosx.github.io/RawBrowse/developers.html): building, dependencies and project layout
- [Architecture](Docs/ARCHITECTURE.md): how RawBrowse works inside

The documentation's source is in [site](site); pushing changes there to `main` publishes them.

## Building from source

Requires Xcode 27 and Swift 6.

```sh
open RawBrowse.xcodeproj
```

Run the tests with `make test-full`. See [Developers](https://rsyncosx.github.io/RawBrowse/developers.html) for command-line builds and releases.

## Licence

RawBrowse is released under the [MIT licence](Licence.MD). AI models have their own licences; see [ModelAssets](ModelAssets/README.md).
