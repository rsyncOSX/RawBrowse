---
title: What's new
nav_order: 4
---

# What's new
{: .no_toc }

## On this page
{: .no_toc .text-delta }

- TOC
{:toc}

## Version 1.3.7

- **Close-ups follows the photo you open**: double-clicking a photo now also selects it, so Close-ups shows that photo instead of the one selected before. The same goes for **Find Similar Images** in the right-click menu.
- **Folders open with nothing selected**: RawBrowse no longer selects the first photo when you open a folder or go back from search results. Click a photo, or press an arrow key to start at the first one.

## Version 1.3.6

- **Soft-frame status in the toolbar**: what the check says about the selected photo, and **Highlight**, moved from the bottom bars to the toolbar. The toolbar and the thumbnail row no longer shift from photo to photo.
- **Gentler RAW 9 contrast**: **Contrast** is now a curve around middle gray, so dark tones are no longer pushed to black. Photos already edited with the old contrast keep their look until you move the slider.
- **Shorter RAW 9 panel**: sliders the decoder doesn't support for a photo are hidden instead of dimmed. Highlight recovery and gamut mapping are under **Advanced**. Saved edits are kept.
- **Undo RAW 9 edits**: ⌘Z and ⇧⌘Z, or the arrows at the top of the panel, step through the edits to the photo until you quit RawBrowse. One slider drag is one step.
- **Paste leaves the crop alone**: pasting adjustments keeps the photo's own crop and straightening. Use ⇧⌘V or the Paste menu to include them.
- **Easier temperature and detail sliders**: the temperature slider gives most of its travel to common values, and noise and detail contrast show the actual amount, as sharpness does.

## Version 1.3.5

- **Every key on one sheet**: press `?` or ⌘/ to see all shortcuts.
- **View menu**: sorting, filtering and everything zoom can show are now in the menu bar.
- **One meaning per key**: H shows or hides the zoom controls (it was P), Space opens and closes a photo, 0 fits it, and C shows Close-ups. N, P and X no longer do anything.
- **Quieter zoom view**: one small row of controls that fades when the pointer rests. Info, focus point, subject outline and unedited RAW are under its **Overlays** menu. The arrow buttons are gone.
- **Quieter window**: the CLIP index and Soft Frames share the **Checks** button, the Preview button is gone, and the bar below the grid appears only when it has something to show.
- **Photo first in Close-ups**: each card now starts with the photo, edge to edge, with the overview in its corner. The region controls fold away and stay as you left them, and the detected-faces section appears only when it has something to show.
- **The photo stays put when opening Close-ups**: in zoom, the panel now floats over the photo, next to the RAW 9 panel.
- **Full screen with Return**: Return now shows the selected photo on the whole screen, from the grid or zoom. Esc closes it and leaves full screen. Space still shows the photo in the window.

## Version 1.3.4

- **The photo stays put when editing RAW**: the RAW 9 panel now floats over the photo instead of taking width from it, so the photo no longer moves sideways when the panel appears. The panel also stays up while the next RAW photo loads.
- **The selected photo stays centred in the thumbnail row**: in zoom, this now includes the first and last photos, and the row re-centres after you resize the window or change the sort order.

## Version 1.3.3

- **Check for soft frames**, as in RawCull: the **Soft Frames** button measures every photo in the open folder with SAM 3 and marks **Possibly soft**, **No subject** and **Off subject**. Highlight one kind of mark to pick it out. See [Soft frames](guide/ai.md#soft-frames).
- **Find Sharpest looks at the animal's head**: for birds and other animals, it now measures the animal and its head in the camera's full-size preview, where slight blur shows. Soft frames are marked **Possibly soft** and rank after the others, also when a whole burst is soft. This takes a few seconds more per photo; repeating a review is quicker until you quit RawBrowse. People and cars are compared as before.

## Version 1.3.2

- **Preview shows only the photo**: the toolbar's **Preview** button and Return now open the selected photo without controls or thumbnails. Press P or click **Preview** again to bring them back. Double-click still opens zoom with its controls.
- **Cleaner window**: the CLIP index panel is now a toolbar button. Its icon shows the index state and indexing progress; click it for details and actions. The sidebar holds only folders.
- **Create an index from search**: click the search field in a folder without an index, and RawBrowse offers to create one.
- **Controls when you need them**: **Compare** and **Find Sharpest** appear when at least two photos are selected, and **Exports** while there are exports to show. **Refresh Folder** is in the **Workspace** menu (⇧⌘R), and forgetting favorites and folder access moved to **Settings › Catalogs**.
- **More in the menu bar**: Preview, Close-ups, Exports and the index actions are now in the **Workspace** and **AI** menus.

## Version 1.3.1

- **RAW in Compare**: click **RAW** (or press R) to develop the compared RAW files. Photos with saved RAW 9 adjustments show them; the others use the decoder's defaults. J returns to the camera previews.
- **Clear the selection**: click outside the thumbnails in the grid to deselect all photos.
- **Pick photos to compare in zoom**: Command-click or Shift-click thumbnails in the zoom view's thumbnail row to select more photos. The photo on screen stays selected, and the other selected thumbnails get a white border. With two to four selected, click **Compare** below the row or press ⌘K.
- **Pan each compared photo on its own**: in Compare, zoom still applies to all photos, but dragging now moves only the photo under the pointer, so you can look at the same subject even when it moved between frames. Fit (0) centers them all again.

## Version 1.3.0

- **Sort and filter**: sort a folder by name or capture time, and show only photos with at least a chosen number of stars or hide rejected ones. Ratings from other editors now also show on the thumbnails.
- **Compare**: select two to four photos and press ⌘K to see them side by side with the same zoom and position.
- **Show in Finder and Open With**: right-click a photo to find it in Finder or open it in another app.
- **HEIC**: HEIC and HEIF photos now appear in the grid.

## Version 1.2.2

### Live folder updates

- **The grid follows changes on disk**: when images in the open folder are added, deleted, renamed or changed in Finder, Terminal or another app, the grid updates by itself. Only new or changed images get new thumbnails, and your selection is kept. See [Browsing and viewing](guide/browsing.md).
- If the selected image is deleted, the nearest remaining one is selected.
- A thumbnail made while a file is still being copied is no longer saved as the finished one.

### Saved catalogs

- **Settings › Catalogs** lists every saved catalog, including ones on disks that are not connected, and lets you delete them one by one. No files are deleted.
- A saved catalog that is not available is now reported in a short message at the bottom of the window instead of a dialog. RawBrowse tries it again when a disk is connected.

### Zoom

- **Thumbnail row**: a small scrollable row at the bottom of the zoom view marks the photo on screen and shows its name and position, such as "12 of 240". Click a thumbnail to jump to that photo; Command-click or Shift-click selects more photos to compare.

### Sidebar

- **Click to open folders**: clicking a folder now selects it and opens its subfolders. Click its arrow to close them again.

## Version 1.2.1

### Eye state in Close-ups

- **Open or closed eyes**: each detected face in the Close-ups panel now shows whether its eyes look open, closed or unclear. Hover the badge to see the measurement for each eye. See [Browsing and viewing](guide/browsing.md).
- Eye state is measured from Vision's eye contours on the same preview the faces were found in, using the thresholds RawCull uses. A face counts as closed if either eye is closed. Very small eyes and faces turned away are reported as unclear.
- Results are cached on disk, so a photo is measured only once until it changes.

## Version 1.2.0

### RAW 9 editing

- **More decoder controls**: local tone map and highlight recovery under **Light**; color noise reduction, detail, moiré reduction and despeckle under **Detail**; lens correction and gamut mapping under **RAW options**. Each starts at the decoder's default for the photo. Controls the decoder doesn't support for a photo are dimmed with a note. See [RAW 9 editing and export](guide/raw-9.md).
- **Edited / Unedited**: press `\` or click the eye button to compare your adjustments with the unedited image. Crop and straightening stay in place, and switching back and forth is instant.
- Adjustments saved by earlier versions open unchanged.

### Histogram

- **Clipping warnings**: markers in the histogram's top corners show when shadows or highlights are clipped, and by how much. See [Browsing and viewing](guide/browsing.md).

### Faster and smoother

- **Launch**: the SAM 3 model now loads in the background, which removes a pause of about 1.7 seconds at launch.
- **Zoom**: moving between photos no longer pauses for 90–120 ms each time a new image appears.
- **RAW sliders**: dragging a slider redraws only that slider, not the whole panel, so editing stays responsive.
- **Zoom, grid and toolbar**: changing the selection, zooming or pressing an arrow key redraws only the parts of the window that changed.
- **Sidebar**: much less disk access on the main thread while the sidebar updates.
