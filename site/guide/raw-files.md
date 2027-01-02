---
title: Supported RAW files
nav_order: 2
parent: User guide
---

# Supported RAW files
{: .no_toc }

RawBrowse reads Sony ARW files with its own parser, including the camera's focus point. Nikon NEF and Adobe DNG have their own handling too, and other RAW formats are opened through macOS.

## On this page
{: .no_toc .text-delta }

- TOC
{:toc}

## Overview

| Format | Thumbnails and preview | Focus point | CLIP search |
|---|---|---|---|
| Sony ARW | Own parser | Yes | Yes |
| Nikon NEF | macOS, then own parser | Z-series layout only | No |
| Adobe DNG | macOS, then own parser | Only from standard EXIF | No |
| Other RAW formats | macOS only | Only from standard EXIF | No |

RawBrowse shows the JPEG the camera stored inside the RAW file, which is why browsing is fast. If a `.jpg` with the same name is next to the RAW file, that JPEG is used for the full preview instead. Developing the RAW data itself is a separate step; see [RAW 9 support](#raw-9-support).

## Sony ARW

RawBrowse finds the embedded JPEGs and the focus point in the file itself. It does not need macOS to support the camera, so ARW files too new for the macOS RAW decoder can still be browsed.

### Cameras

The parser is written for the file layouts of these cameras, including their focus points:

| Camera | Model name in the file |
|---|---|
| Sony α1 | ILCE-1 |
| Sony α1 II | ILCE-1M2 |
| Sony α7 V | ILCE-7M5 |
| Sony α7R V | ILCE-7RM5 |
| Sony α7R VI | ILCE-7RM6 |
| Sony α9 III | ILCE-9M3 |

ARW files from other Sony cameras are not blocked. They use the same parser, and the focus point appears if the camera records it in the same way.

### Focus point

Sony cameras store the focus location in the file's MakerNote. RawBrowse reads it directly and turns it to match photos taken in portrait orientation. It is used to:

- mark the focus point in zoom (press A);
- center close-ups with **Use AF point**;
- measure sharpness in [Find Sharpest](ai.md#find-sharpest);
- mark **Off subject** in the [soft-frame check](ai.md#soft-frames).

The focus point says where the camera focused, not that the photo is sharp there. Sony cameras report the exact middle of the frame when they have no focus lock. Find Sharpest's detail measurement and the soft-frame check therefore ignore a point in the exact middle, but zoom still shows it.

### RAW type and size

The information panel in zoom (press E) shows the compression as **RAW Type**: Uncompressed, Compressed or Lossless Compressed. **RAW Size** is L, M or S, worked out from the photo's pixel count and the camera model.

## Nikon NEF

Thumbnails and previews come from the JPEGs inside the file. The focus point is read from the layout used by the Nikon Z series, and was developed with the Z9 as the target. Older Nikon DSLRs store it differently, so their focus point is usually not shown.

## Adobe DNG

Thumbnails and previews come from the rendered images inside the file. DNG has no common place for a camera's focus point, so one is shown only if the file has the standard EXIF subject area.

## Other RAW formats

These files appear in the grid and are opened by macOS:

| Brand | Extensions |
|---|---|
| Canon | `.cr2`, `.cr3`, `.crw` |
| Casio | `.bay` |
| Epson | `.erf` |
| Fujifilm | `.raf` |
| Hasselblad | `.3fr`, `.fff` |
| Kodak | `.dcr`, `.kdc` |
| Leaf | `.mos` |
| Leica | `.rwl` |
| Mamiya | `.mef` |
| Minolta | `.mrw` |
| Nikon compact cameras | `.nrw` |
| Olympus / OM System | `.orf` |
| Panasonic | `.rw2` |
| Pentax / Ricoh | `.pef`, `.ptx` |
| Phase One | `.iiq` |
| Samsung | `.srw` |
| Sigma | `.x3f` |
| Sony, before ARW | `.sr2`, `.srf` |

A format in this list does not mean every camera works. Thumbnails depend on macOS supporting the camera, and the full preview needs an embedded JPEG that macOS can find. The focus point is shown only if the file has the standard EXIF subject area.

## RAW 9 support

[RAW 9 editing](raw-9.md) uses Apple's decoder, not RawBrowse's parser, and has its own list of cameras. A camera can be fully supported for browsing and focus points without RAW 9, and the other way round. RawBrowse checks each file and offers **RAW 9** in zoom when the decoder supports it.

**Settings › Images** lists the Sony cameras that the decoder on your Mac supports. The list changes with macOS updates, and support can also depend on the camera's RAW compression mode.
