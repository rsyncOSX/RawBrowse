---
title: Developers
nav_order: 5
---

# Developers
{: .no_toc }

## On this page
{: .no_toc .text-delta }

- TOC
{:toc}

## Based on RawCull

RawBrowse's major and important basic functions are all copied from [RawCull](https://github.com/rsyncOSX/RawCull), a photo culling app by the same developer. Among them are:

- subject outlines and the sharpness measurements behind [Find Sharpest](guide/ai.md#find-sharpest);
- the [soft-frame check](guide/ai.md#soft-frames), its rules and its limits;
- eye state in [Close-ups](guide/browsing.md), with the same thresholds;
- placing the camera's focus point on photos in any orientation.

The copied code is meant to stay in step with RawCull, so a fix in one app usually belongs in the other too. See the [RawCull documentation](https://rawcull.netlify.app/docs/) for more about that app.

## Building from source

Open the project in Xcode:

```sh
open RawBrowse.xcodeproj
```

Build from the command line:

```sh
xcodebuild -project RawBrowse.xcodeproj -scheme RawBrowse -destination 'platform=macOS,arch=arm64' -onlyUsePackageVersionsFromResolvedFile build
```

Run the tests:

```sh
make test-full
```

`make test-smoke` runs only the CLIP feature tests.

Create a Release archive and a development-signed app for local testing:

```sh
make archive
open build/RawBrowse.app
```

Create a debug archive:

```sh
make debug
```

### Releases

`make build` archives, signs with Developer ID, notarizes, staples and packages a DMG for GitHub releases. Configure your signing identities and notary credentials first. Export options for App Store Connect are in `exportOptionsAppStore.plist`.

AI models are published separately from app releases, and no model files are checked in. See [ModelAssets/README.md](https://github.com/rsyncOSX/RawBrowse/blob/main/ModelAssets/README.md) for how to publish models and their manifest.

## Documentation

- [Architecture](https://github.com/rsyncOSX/RawBrowse/blob/main/Docs/ARCHITECTURE.md): how RawBrowse works inside, for developers.
- [Documentation index](https://github.com/rsyncOSX/RawBrowse/blob/main/Docs/README.md): performance reports and archived design notes.
- [Model publishing](https://github.com/rsyncOSX/RawBrowse/blob/main/ModelAssets/README.md): preparing and publishing AI model files.

## Swift package dependencies

Packages are pinned to exact versions in the Xcode project. Resolved revisions are recorded in `RawBrowse.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`.

| Package | Version | Used for |
|---|---:|---|
| [RawParserKit](https://github.com/rsyncOSX/RawParserKit) | 1.3.3 | RAW formats, thumbnails, embedded previews, metadata and focus points |
| [PhotoAIKit](https://github.com/rsyncOSX/PhotoAIKit) | 3.1.0 | Core AI CLIP and SAM 3, embeddings, subject masks and workflow contracts |
| [PhotoAnalysisKit](https://github.com/rsyncOSX/PhotoAnalysisKit) | 1.4.3 | Sharpness measurement for Find Sharpest; face evidence for eye state |
| [PhotoEvidenceKit](https://github.com/rsyncOSX/PhotoEvidenceKit) | 1.1.7 | Close-ups, detected faces and animal landmarks |
| [RawCullCore](https://github.com/rsyncOSX/RawCullCore) | 1.1.5 | Luminance histogram |

These packages are pulled in indirectly through PhotoAIKit:

| Package | Version | Role |
|---|---:|---|
| `coreai-models` | 1.0.0 | Apple Core AI model support |
| `swift-transformers` | 1.4.0 | Tokenizers and transformer support |
| `swift-huggingface` | 1.0.1 | Model metadata and download support |
| `swift-jinja` | 3.2.1 | Prompt templates |
| `xgrammar` | 0.2.2 | Constrained generation for Core AI language models |
| `yyjson` | 0.13.0 | JSON parsing |
| `swift-crypto` | 4.5.2 | Cryptography |
| `swift-asn1` | 1.7.4 | ASN.1 support for cryptography |
| `swift-collections` | 1.7.6 | Collection types |
| `eventsource` | 1.6.0 | Server-sent events |

## Project layout

| Path | Contents |
|---|---|
| `RawBrowse/Main` | App entry point, menus, quit handling and the composition root |
| `RawBrowse/Features` | One folder per feature (Browser, Zoom, Compare, RAW9, CLIP, DeepReview, CloseUps, EyeState, ModelDownloads, Settings, About), each with its model and views |
| `RawBrowse/Infrastructure` | Image loading and caches, folder access, concurrency helpers, logging |
| `RawBrowse/Resources` | Bundled, checksum-verified model licences |
| `RawBrowseTests` | Swift Testing suites |
| `site` | This documentation site, published to GitHub Pages |
| `Docs` | Architecture, performance reports and archived design notes |
| `ModelAssets` | Model manifest template, notices and publishing instructions |
| `Scripts` | Release script and performance-measurement helpers |
| `RawBrowse.entitlements` | Sandbox entitlements |
| `Makefile` | Build, test, archive and release automation |
| `exportOptions*.plist` | Archive export settings (Developer ID, App Store Connect, debug) |
