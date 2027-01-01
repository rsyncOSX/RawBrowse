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

## Contents

- [What's new in 1.3.6](#whats-new-in-136)
- [What's new in 1.3.5](#whats-new-in-135)
- [What's new in 1.3.4](#whats-new-in-134)
- [What's new in 1.3.3](#whats-new-in-133)
- [What's new in 1.3.2](#whats-new-in-132)
- [What's new in 1.3.0](#whats-new-in-130)
- [What's new in 1.2.2](#whats-new-in-122)
- [What's new in 1.2.1](#whats-new-in-121)
- [What's new in 1.2.0](#whats-new-in-120)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Sandboxed by design](#sandboxed-by-design)
- [Browsing and viewing](#browsing-and-viewing)
- [RAW 9 editing and export](#raw-9-editing-and-export)
- [AI features](#ai-features)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Where RawBrowse stores data](#where-rawbrowse-stores-data)
- [Privacy policy](#privacy-policy)
- [Building from source](#building-from-source)
- [Documentation](#documentation)
- [Swift package dependencies](#swift-package-dependencies)
- [Project layout](#project-layout)

## What's new in 1.3.6

- **Soft-frame status in the toolbar**: what the check says about the selected photo, and **Highlight**, moved from the bottom bars to the toolbar. The toolbar and the thumbnail row no longer shift from photo to photo.
- **Gentler RAW 9 contrast**: **Contrast** is now a curve around middle gray, so dark tones are no longer pushed to black. Photos already edited with the old contrast keep their look until you move the slider.
- **Shorter RAW 9 panel**: sliders the decoder doesn't support for a photo are hidden instead of dimmed. Highlight recovery and gamut mapping are under **Advanced**. Saved edits are kept.
- **Undo RAW 9 edits**: ⌘Z and ⇧⌘Z, or the arrows at the top of the panel, step through the edits to the photo until you quit RawBrowse. One slider drag is one step.
- **Paste leaves the crop alone**: pasting adjustments keeps the photo's own crop and straightening. Use ⇧⌘V or the Paste menu to include them.
- **Easier temperature and detail sliders**: the temperature slider gives most of its travel to common values, and noise and detail contrast show the actual amount, as sharpness does.

## What's new in 1.3.5

- **Every key on one sheet**: press `?` or ⌘/ to see all shortcuts.
- **View menu**: sorting, filtering and everything zoom can show are now in the menu bar.
- **One meaning per key**: H shows or hides the zoom controls (it was P), Space opens and closes a photo, 0 fits it, and C shows Close-ups. N, P and X no longer do anything.
- **Quieter zoom view**: one small row of controls that fades when the pointer rests. Info, focus point, subject outline and unedited RAW are under its **Overlays** menu. The arrow buttons are gone.
- **Quieter window**: the CLIP index and Soft Frames share the **Checks** button, the Preview button is gone, and the bar below the grid appears only when it has something to show.
- **Photo first in Close-ups**: each card now starts with the photo, edge to edge, with the overview in its corner. The region controls fold away and stay as you left them, and the detected-faces section appears only when it has something to show.
- **The photo stays put when opening Close-ups**: in zoom, the panel now floats over the photo, next to the RAW 9 panel.
- **Full screen with Return**: Return now shows the selected photo on the whole screen, from the grid or zoom. Esc closes it and leaves full screen. Space still shows the photo in the window.

## What's new in 1.3.4

- **The photo stays put when editing RAW**: the RAW 9 panel now floats over the photo instead of taking width from it, so the photo no longer moves sideways when the panel appears. The panel also stays up while the next RAW photo loads.
- **The selected photo stays centred in the thumbnail row**: in zoom, this now includes the first and last photos, and the row re-centres after you resize the window or change the sort order.

## What's new in 1.3.3

- **Check for soft frames**, as in RawCull: the **Soft Frames** button measures every photo in the open folder with SAM 3 and marks **Possibly soft**, **No subject** and **Off subject**. Highlight one kind of mark to pick it out. See [Soft frames](#soft-frames).
- **Find Sharpest looks at the animal's head**: for birds and other animals, it now measures the animal and its head in the camera's full-size preview, where slight blur shows. Soft frames are marked **Possibly soft** and rank after the others, also when a whole burst is soft. This takes a few seconds more per photo; repeating a review is quicker until you quit RawBrowse. People and cars are compared as before.

## What's new in 1.3.2

- **Preview shows only the photo**: the toolbar's **Preview** button and Return now open the selected photo without controls or thumbnails. Press P or click **Preview** again to bring them back. Double-click still opens zoom with its controls.
- **Cleaner window**: the CLIP index panel is now a toolbar button. Its icon shows the index state and indexing progress; click it for details and actions. The sidebar holds only folders.
- **Create an index from search**: click the search field in a folder without an index, and RawBrowse offers to create one.
- **Controls when you need them**: **Compare** and **Find Sharpest** appear when at least two photos are selected, and **Exports** while there are exports to show. **Refresh Folder** is in the **Workspace** menu (⇧⌘R), and forgetting favorites and folder access moved to **Settings › Catalogs**.
- **More in the menu bar**: Preview, Close-ups, Exports and the index actions are now in the **Workspace** and **AI** menus.

## What's new in 1.3.1

- **RAW in Compare**: click **RAW** (or press R) to develop the compared RAW files. Photos with saved RAW 9 adjustments show them; the others use the decoder's defaults. J returns to the camera previews.
- **Clear the selection**: click outside the thumbnails in the grid to deselect all photos.
- **Pick photos to compare in zoom**: Command-click or Shift-click thumbnails in the zoom view's thumbnail row to select more photos. The photo on screen stays selected, and the other selected thumbnails get a white border. With two to four selected, click **Compare** below the row or press ⌘K.
- **Pan each compared photo on its own**: in Compare, zoom still applies to all photos, but dragging now moves only the photo under the pointer, so you can look at the same subject even when it moved between frames. Fit (0) centers them all again.

## What's new in 1.3.0

- **Sort and filter**: sort a folder by name or capture time, and show only photos with at least a chosen number of stars or hide rejected ones. Ratings from other editors now also show on the thumbnails.
- **Compare**: select two to four photos and press ⌘K to see them side by side with the same zoom and position.
- **Show in Finder and Open With**: right-click a photo to find it in Finder or open it in another app.
- **HEIC**: HEIC and HEIF photos now appear in the grid.

## What's new in 1.2.2

### Live folder updates

- **The grid follows changes on disk**: when images in the open folder are added, deleted, renamed or changed in Finder, Terminal or another app, the grid updates by itself. Only new or changed images get new thumbnails, and your selection is kept. See [Browsing and viewing](#browsing-and-viewing).
- If the selected image is deleted, the nearest remaining one is selected.
- A thumbnail made while a file is still being copied is no longer saved as the finished one.

### Saved catalogs

- **Settings › Catalogs** lists every saved catalog, including ones on disks that are not connected, and lets you delete them one by one. No files are deleted.
- A saved catalog that is not available is now reported in a short message at the bottom of the window instead of a dialog. RawBrowse tries it again when a disk is connected.

### Zoom

- **Thumbnail row**: a small scrollable row at the bottom of the zoom view marks the photo on screen and shows its name and position, such as "12 of 240". Click a thumbnail to jump to that photo; Command-click or Shift-click selects more photos to compare.

### Sidebar

- **Click to open folders**: clicking a folder now selects it and opens its subfolders. Click its arrow to close them again.

## What's new in 1.2.1

### Eye state in Close-ups

- **Open or closed eyes**: each detected face in the Close-ups panel now shows whether its eyes look open, closed or unclear. Hover the badge to see the measurement for each eye. See [Browsing and viewing](#browsing-and-viewing).
- Eye state is measured from Vision's eye contours on the same preview the faces were found in, using the thresholds RawCull uses. A face counts as closed if either eye is closed. Very small eyes and faces turned away are reported as unclear.
- Results are cached on disk, so a photo is measured only once until it changes.

## What's new in 1.2.0

### RAW 9 editing

- **More decoder controls**: local tone map and highlight recovery under **Light**; color noise reduction, detail, moiré reduction and despeckle under **Detail**; lens correction and gamut mapping under **RAW options**. Each starts at the decoder's default for the photo. Controls the decoder doesn't support for a photo are dimmed with a note. See [RAW 9 editing and export](#raw-9-editing-and-export).
- **Edited / Unedited**: press `\` or click the eye button to compare your adjustments with the unedited image. Crop and straightening stay in place, and switching back and forth is instant.
- Adjustments saved by earlier versions open unchanged.

### Histogram

- **Clipping warnings**: markers in the histogram's top corners show when shadows or highlights are clipped, and by how much. See [Browsing and viewing](#browsing-and-viewing).

### Faster and smoother

- **Launch**: the SAM 3 model now loads in the background, which removes a pause of about 1.7 seconds at launch.
- **Zoom**: moving between photos no longer pauses for 90–120 ms each time a new image appears.
- **RAW sliders**: dragging a slider redraws only that slider, not the whole panel, so editing stays responsive.
- **Zoom, grid and toolbar**: changing the selection, zooming or pressing an arrow key redraws only the parts of the window that changed.
- **Sidebar**: much less disk access on the main thread while the sidebar updates.

## Requirements

- macOS 27 or later
- A Mac with Apple silicon (M-series)
- Xcode 27 and Swift 6 to build from source
- The AI features need their model downloaded once (see [AI models](#ai-models)). Browsing, viewing and editing work without them.

## Getting started

1. Open RawBrowse. The sidebar shows two sections:
   - **Locations**: your home folder and every connected disk. Disks appear and disappear as you connect and eject them.
   - **Favorites**: folders you use often.
2. Click the arrow next to your home folder. The first time, RawBrowse asks for permission with a standard macOS Open panel that is already pointing at the folder. Click **Allow Access**. Do this once for Home and once for each disk; RawBrowse remembers the permission.
3. Click a folder to select it and open its subfolders; click its arrow to close them again. Each folder shows how many photos it contains. Select a folder to see its photos as thumbnails.
4. To keep a folder one click away, right-click it and choose **Add to Favorites**. Right-click a favorite to remove it.

There is no "open folder" step: everything starts from the sidebar.

## Sandboxed by design

RawBrowse runs in the macOS **App Sandbox**. The sandbox is a set of walls macOS puts around an app: a sandboxed app can only read and write the files and folders you have explicitly given it, can't see other apps' data, and can only use the system features it declared in advance.

RawBrowse declares only what it needs:

| Permission | Why RawBrowse needs it |
|---|---|
| Files you choose (read and write) | Read your photos, and write edit sidecars, exports and search indexes in folders you allow. |
| Remember your choices (security-scoped bookmarks) | Keep access to Home, disks and favorites between launches, so you only allow each place once. |
| Outgoing network connections | Download the optional AI models from GitHub. Nothing is uploaded. |

Why this matters:

- **Your photos stay yours.** RawBrowse can't read anything you haven't allowed, so a bug or a malicious file can't reach your documents, mail or other apps' data.
- **You stay in control.** Access is granted through a standard macOS panel that RawBrowse can't fake or skip. You can revoke everything in **Settings › Catalogs** (**Forget Favorites and Folder Access**); RawBrowse then asks again.
- **AI stays on your Mac.** Models, indexes and analysis results stay inside the app's container or next to your photos. The only network access is downloading models, and those files are checked against published SHA-256 checksums before use.
- **It's what the Mac App Store requires.** Keeping the sandbox means RawBrowse can be distributed through the App Store as well as GitHub.

This is why RawBrowse asks once for your home folder and for each disk, instead of reading everything on its own.

## Browsing and viewing

- **Grid**: thumbnails for every supported file in the selected folder. Select with click, ⌘-click and ⇧-click, or the arrow keys. Click outside the thumbnails to clear the selection.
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

## RAW 9 editing and export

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

## AI features

All AI runs on your Mac with Apple's Core AI. Search, Find Similar, Find Sharpest, the soft-frame check and the index actions are also listed in the **AI** menu.

### AI models

Open **RawBrowse › Settings › AI Models**, then **Download AI Models**:

| Model | Used for | Notes |
|---|---|---|
| DataComp CLIP | Text search, Find Similar, subject labels for Find Sharpest | |
| Meta SAM 3 | Find Sharpest and the soft-frame check | Requires accepting the SAM licence first |

Models download from [rsyncOSX/AI-models](https://github.com/rsyncOSX/AI-models) using its `manifest.json`. Every file is checked against the manifest's size and SHA-256 before the model is installed. Downloads show progress and can be cancelled, retried, removed and shown in Finder. If the manifest isn't published, the app says so.

### Search with CLIP

CLIP search needs an index. An index is stored in a hidden `.clipbench` folder inside the folder you index, and covers that folder and all its subfolders.

1. Select a photo folder. Its sidebar row shows its index status:
   - green **CLIP**: the folder has an up-to-date index;
   - amber **CLIP · N new**: N photos were added or changed since indexing;
   - dashed **No index**: a favorite that no index covers.

   Folders inside an indexed folder show no badge; the **CLIP Index** button in the toolbar says which index covers the selected folder.
2. Click the **CLIP Index** button in the toolbar, then **Create Index**, **Update Index** or **Rebuild Index**. The same action is in the **AI** menu, and at the search field when a folder has no index. Indexing never starts by itself. Home and whole disks can't be indexed; choose a photo folder inside them.
3. Type what you're looking for in the search field in the toolbar (⌘F) and press Return. Results replace the grid; clear the field or choose **Back to Folder** to return.
4. Right-click a photo and choose **Find Similar Images** (⇧⌘F) to rank visually similar photos.

Each folder is covered by one index. If you index a folder whose subfolders already have their own indexes, RawBrowse asks first, reuses their work for photos that haven't changed, and moves the old `.clipbench` folders to the Trash once the new index is saved. Cancelling leaves them as they were.

**Settings › CLIP Indexes** lists every index in the folders loaded in the sidebar and can check, update or rebuild any of them. The search result limit (10–500, default 50) is in **Settings › AI Models**.

CLIP indexing currently covers JPEG, PNG, HEIC/HEIF, TIFF and Sony ARW, which is fewer formats than the browser shows.

### Find Sharpest

Select two or more frames of a burst and choose **Find Sharpest** in the bar below the grid (⇧⌘S). The button appears once the SAM 3 model is installed. Find Sharpest:

1. measures the sharpness of each frame with PhotoAnalysisKit, using the camera's autofocus point and ISO;
2. labels the subject with CLIP (bird, person, animal, …);
3. finds the subject with SAM 3 and measures the detail inside it. For animals, it measures the animal and its head in the camera's full-size preview;
4. compares each frame with the sharpest one.

Progress and **Cancel** show in the bar below the grid while it runs. When it finishes, each reviewed thumbnail gets a verdict: **Sharpest**, **Nearly as sharp** (within 5 %, too close to call), **Slightly softer**, **Soft**, or **No subject**. Animals get **Possibly soft** instead of **Soft**: the head shows little fine detail, or, when the head can't be found, the frame has less than half the detail of the sharpest one. Every frame of a burst can be possibly soft. A warning sign means focus may be on the background, or the AF point is off the subject; hover the badge for details. The sharpest frame is focused, and the rest of the selection stays selected.

To compare frames yourself, double-click one to open zoom, press S to show the subject outline, and use the arrow keys to move between frames. With more than 12 frames selected, the 12 sharpest are reviewed.

### Soft frames

Open a folder and click **Checks** in the toolbar, then **Check for Soft Frames** (also in the **AI** menu). It needs the SAM 3 model and never changes ratings or files.

1. Every photo in the folder is checked, one at a time: SAM 3 finds the animal and its head in the camera's full-size preview. The first run takes a few seconds per photo. **Cancel** keeps the photos already measured.
2. Marks appear on the thumbnails as the check goes.

The marks:

- **Possibly soft**: little fine detail in the head. The limit is fixed, so photos are not compared with each other. A photo without a clear head is not judged;
- **No subject**: no bird or animal was found;
- **Off subject**: the camera's focus point landed beside the subject.

A thumbnail has room for one mark. **Highlight** in the toolbar colors one kind yellow and shows it on every photo that has it. Press V for the next possibly soft photo. Next to it, the toolbar says how the selected photo's head was judged and where focus landed, in the grid and in zoom.

Results are saved in RawBrowse's cache, so a checked folder shows its marks again until a photo or the model changes. They are not shared with RawCull, which checks bursts instead.

## Keyboard shortcuts

| Where | Shortcut | Action |
|---|---|---|
| Anywhere | ⌘1 | Image Browser |
| Anywhere | ⇧⌘R | Refresh folder |
| Anywhere | ⌘F | Search by description |
| Anywhere | ⇧⌘F | Find similar images |
| Anywhere | ⇧⌘S | Find sharpest frame in the selection |
| Sidebar | ↑ ↓ / ← → | Move between folders / collapse and expand |
| Grid | Arrow keys | Change selection |
| Grid | Space | Show only the photo (H shows the zoom controls) |
| Grid, Zoom | Return | Show only the photo, full screen; again closes it |
| Grid, Zoom | C | Show or hide Close-ups |
| Grid, Zoom, Compare | ? or ⌘/ | All shortcuts |
| Grid, Zoom | ⌘K | Compare two to four selected photos |
| Grid, Zoom | V | Next possibly soft frame |
| Zoom | ⌘-click / ⇧-click thumbnail | Select more photos to compare |
| Grid, Zoom | ⌥⌘R | Show in Finder |
| Compare | + / − / 0 | Zoom all photos in / out / fit |
| Compare | Drag | Move one photo |
| Compare | R / J | Developed RAW / camera previews |
| Compare | Esc | Close the comparison |
| Grid, Zoom | ⌘C | Copy originals for pasting in Finder |
| Zoom | Arrow keys | Next / previous photo |
| Zoom | H | Image-only view (zoom and pan stay active) |
| Zoom | 0 | Fit |
| Zoom | E | Histogram and EXIF |
| Zoom | A | Autofocus point |
| Zoom | S | Subject outline from Find Sharpest |
| Zoom (RAW 9) | `\` | Edited / unedited |
| Zoom (RAW 9) | ⌘C / ⌘V | Copy / paste adjustments |
| Zoom (RAW 9) | ⇧⌘V | Paste with crop and straightening |
| Zoom (RAW 9) | ⌘Z / ⇧⌘Z | Undo / redo an edit |
| Zoom | + / − | Zoom in / out |
| Zoom | Space, Esc | Close zoom |

## Where RawBrowse stores data

| What | Where |
|---|---|
| Settings, favorites and folder access | `~/Library/Containers/no.blogspot.RawBrowse/Data/Library/Application Support/RawBrowse/` |
| AI models | Same folder, under `AI-models/` |
| Thumbnail, preview, mask and eye-state caches | `~/Library/Containers/no.blogspot.RawBrowse/Data/Library/Caches/RawBrowse/` |
| CLIP indexes | A hidden `.clipbench` folder inside each indexed folder |
| RAW 9 adjustments | `<photo>.rawcull-raw9.json` next to each edited photo |
| Exports | Wherever you save them |

## Privacy policy

Effective date: October 1, 2026.

RawBrowse processes your photographs on your Mac. The app does not collect or transmit your photographs, image metadata, search queries, prompts, embeddings or AI assessments to the developer. It does not include advertising, tracking or analytics, and does not require an account.

### Local access and storage

RawBrowse runs in the macOS App Sandbox and can only access folders you allow through macOS permission panels. It reads photographs and their metadata to show previews, search and run local AI analysis. CLIP and SAM 3 run locally; photographs and prompts are not uploaded for AI processing.

App settings, remembered folder access, image caches and downloaded models are stored locally. RAW 9 edits are stored in JSON sidecars next to the original photographs, and exports are saved where you choose. Search indexes are stored in the hidden `.clipbench` folder inside each indexed folder and may contain image paths and embeddings. These files remain until you remove them or use the cleanup controls.

You can clear image caches in **Settings › Cache**, remove models in **Download AI Models**, forget favorites and folder access or delete single saved catalogs in **Settings › Catalogs** (including ones on disks that are not connected), and delete `.clipbench` folders in Finder. Removing the app does not remove indexes, RAW 9 sidecars or exports from your photo folders. You control any copying, backup or synchronisation of those folders with other software.

### Downloads and external links

Optional AI models are downloaded from GitHub, subject to its [Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-privacy-statement). Model downloads do not upload photographs or prompts.

If you open an external model card, licence or other link, your browser connects to that website, whose privacy policy applies.

### Contact and changes

For privacy questions, contact the developer through the [RawBrowse issue tracker](https://github.com/rsyncOSX/RawBrowse/issues). Issues are public; do not include private photographs or other sensitive information. Information you submit there is handled by GitHub under its [Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-privacy-statement).

This policy will be updated if the app's privacy practices change, with the effective date revised above.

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

AI models are published separately from app releases, and no model files are checked in. See [ModelAssets/README.md](ModelAssets/README.md) for how to publish models and their manifest.

## Documentation

- [Architecture](Docs/ARCHITECTURE.md): how RawBrowse works inside, for developers.
- [Documentation index](Docs/README.md): performance reports and archived design notes.
- [Model publishing](ModelAssets/README.md): preparing and publishing AI model files.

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
| `Docs` | Architecture, performance reports and archived design notes |
| `ModelAssets` | Model manifest template, notices and publishing instructions |
| `Scripts` | Release script and performance-measurement helpers |
| `RawBrowse.entitlements` | Sandbox entitlements |
| `Makefile` | Build, test, archive and release automation |
| `exportOptions*.plist` | Archive export settings (Developer ID, App Store Connect, debug) |
