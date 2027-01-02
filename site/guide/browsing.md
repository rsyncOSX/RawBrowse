---
title: Browsing and viewing
nav_order: 1
parent: User guide
---

# Browsing and viewing

- **Grid**: thumbnails for every supported file in the selected folder; see [Supported RAW files](raw-files.md). Select with click, ⌘-click and ⇧-click, or the arrow keys. Click outside the thumbnails to clear the selection.
- **Zoom**: double-click a photo to open it with the zoom controls, press Space to show only the photo in the window, or press Return to show it full screen. Esc closes it. Pan and zoom, move between photos with the arrow keys, and toggle the histogram and EXIF panel (E) or the autofocus point (A), also from the **Overlays** menu below the photo. A row of small thumbnails at the bottom marks the photo on screen and shows its name and position; scroll it and click a thumbnail to jump to that photo. Press H to hide everything but the photo, or to bring the controls back. The controls fade when the pointer rests; move it to bring them back.
- **Clipping warnings**: markers in the histogram's top corners light up when shadows (blue, left) or highlights (red, right) are clipped, and show the share of clipped pixels. A highlight counts as clipped when any color channel is at full white; a shadow when all channels are black. Clipping below 0.05 % of the image, such as a catchlight, is ignored.
- **Metadata**: camera, lens, exposure, ISO, dimensions and focus point.
- **Ratings**: star ratings and rejects written by other editors are shown read-only, from `IMG.xmp` or `IMG.ARW.xmp` sidecars and from XMP embedded in JPEG, HEIC, TIFF and DNG. They show in zoom and on the thumbnails, and update when another editor changes a sidecar. RawBrowse never writes XMP.
- **JPEG sidecars**: when a RAW file has a matching `.jpg` next to it, that JPEG is used for the full preview.
- **Sort and filter**: the toolbar's **Sort and Filter** menu orders the open folder by name or capture time (the camera's clock, including fractions of a second) and filters it by star rating. Photos without a capture time come last. The sort order is remembered; filters are cleared when you quit. Search results keep their own order.
- **Compare**: with two to four photos selected, in the grid or by Command-click or Shift-click in the zoom filmstrip, **Compare** (⌘K) shows their camera previews side by side. Pinch, + and − zoom all of them together; drag moves each photo on its own. Double-click switches between actual pixels and fit. The × on a photo sets it aside, without changing the file, until one is left. **RAW** (R) develops the RAW files at full size, with the RAW 9 settings saved next to each photo or the decoder's defaults when there are none; the line above each photo says which. J shows the camera previews again.
- **Other apps**: right-click a photo and choose **Show in Finder** (⌥⌘R) or **Open With**. If the photo is part of the selection, all selected photos are included.
- **Copy**: **Edit › Copy** (⌘C) copies the selected originals (or the photo shown in zoom) so you can paste them in Finder.
- **Close-ups**: inspect manual close-ups, detected faces and animal landmarks across the selected photos. Each detected face shows whether its eyes look open (green), closed (red) or unclear. The section stays hidden when no face or animal is found. Drag the crop to pan, or drag the blue box in the small overview to choose another region. Below each photo, **Zoom** sets the magnification, **Region** opens the crop size and **Use AF point**, and **•••** pins the photo as a reference, shows it in zoom or resets the view. At the top, **Fit** and **Pixels** set the scale, and **Link** pans and zooms all photos together. In zoom, the panel floats over the photo; beside the grid and Compare it takes its own space.
- **Live updates**: when images in the open folder are added, deleted, renamed or changed in Finder, Terminal or another app, the grid updates by itself and keeps your selection. **Workspace › Refresh Folder** (⇧⌘R) rescans manually, for example on network disks that do not report changes.

Thumbnails and previews are cached in memory and on disk for speed. **Settings › Memory** and **Settings › Cache** control the cache sizes and let you clear them.
