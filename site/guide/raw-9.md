---
title: RAW 9 editing and export
nav_order: 3
parent: User guide
---

# RAW 9 editing and export

In zoom view, switch from **JPG** to **RAW 9** when Apple's RAW decoder supports the camera. Adjust white balance, exposure, noise reduction, sharpness, detail contrast, contrast, saturation, vibrance, shadows and tone, straighten, or crop. Copy and paste adjustments between photos (⌘C, ⌘V); ⇧⌘V also pastes crop and straightening. ⌘Z and ⇧⌘Z undo and redo edits to the photo.

The panel also has the decoder's own controls:

- **Lens**: lens correction, dimmed with a note when the photo has no lens profile.
- **Advanced**: highlight recovery and gamut mapping, both normally best left on.
- Local tone map, color noise, detail, moiré reduction and despeckle appear only when Apple's decoder supports them for the photo.

These start at the decoder's default for each photo. Saturation, vibrance and contrast are applied after the decoder.

**Edited / Unedited**: press `\` or click the eye button in the bottom bar to compare your adjustments with the unedited RAW 9 image. Crop and straightening stay in place so both views line up. Moving a slider or opening another photo returns to the edited view.

- Exposure spans −5 to +5 stops. Noise reduction, sharpness, detail contrast, local tone map, color noise, detail, moiré reduction and despeckle run from 0 to 1. Saturation runs from 0 to 2 (neutral at 1); contrast and vibrance from −1 to +1 (neutral at 0).
- Previews render at your display's resolution; zooming in renders at full resolution. **Settings › Images** chooses 8-bit or 16-bit previews.
- Adjustments are saved automatically next to the original as `<original filename>.rawcull-raw9.json`. The RAW file itself never changes.
- **Export** writes any format ImageIO supports on your Mac, plus 10-bit HEIF and OpenEXR, always at full resolution. Exports keep EXIF, camera, lens and GPS data where the format allows, update dimensions and orientation, and leave out proprietary MakerNotes. Exports run in a queue and keep going when you move to another photo or close zoom.
