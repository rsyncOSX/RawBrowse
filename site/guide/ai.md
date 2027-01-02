---
title: AI features
nav_order: 4
parent: User guide
---

# AI features
{: .no_toc }

All AI runs on your Mac with Apple's Core AI. Search, Find Similar, Find Sharpest, the soft-frame check and the index actions are also listed in the **AI** menu.

## On this page
{: .no_toc .text-delta }

- TOC
{:toc}

## AI models

Open **RawBrowse › Settings › AI Models**, then **Download AI Models**:

| Model | Used for | Notes |
|---|---|---|
| DataComp CLIP | Text search, Find Similar, subject labels for Find Sharpest | |
| Meta SAM 3 | Find Sharpest and the soft-frame check | Requires accepting the SAM licence first |

Models download from [rsyncOSX/AI-models](https://github.com/rsyncOSX/AI-models) using its `manifest.json`. Every file is checked against the manifest's size and SHA-256 before the model is installed. Downloads show progress and can be cancelled, retried, removed and shown in Finder. If the manifest isn't published, the app says so.

## Search with CLIP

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

CLIP indexing currently covers JPEG, PNG, HEIC/HEIF, TIFF and Sony ARW, which is fewer formats than the browser shows. See [Supported RAW files](raw-files.md).

## Find Sharpest

Select two or more frames of a burst and choose **Find Sharpest** in the bar below the grid (⇧⌘S). The button appears once the SAM 3 model is installed. Find Sharpest:

1. measures the sharpness of each frame with PhotoAnalysisKit, using the camera's autofocus point and ISO;
2. labels the subject with CLIP (bird, person, animal, …);
3. finds the subject with SAM 3 and measures the detail inside it. For animals, it measures the animal and its head in the camera's full-size preview;
4. compares each frame with the sharpest one.

Progress and **Cancel** show in the bar below the grid while it runs. When it finishes, each reviewed thumbnail gets a verdict: **Sharpest**, **Nearly as sharp** (within 5 %, too close to call), **Slightly softer**, **Soft**, or **No subject**. Animals get **Possibly soft** instead of **Soft**: the head shows little fine detail, or, when the head can't be found, the frame has less than half the detail of the sharpest one. Every frame of a burst can be possibly soft. A warning sign means focus may be on the background, or the AF point is off the subject; hover the badge for details. The sharpest frame is focused, and the rest of the selection stays selected.

To compare frames yourself, double-click one to open zoom, press S to show the subject outline, and use the arrow keys to move between frames. With more than 12 frames selected, the 12 sharpest are reviewed.

## Soft frames

Open a folder and click **Checks** in the toolbar, then **Check for Soft Frames** (also in the **AI** menu). It needs the SAM 3 model and never changes ratings or files.

1. Every photo in the folder is checked, one at a time: SAM 3 finds the animal and its head in the camera's full-size preview. The first run takes a few seconds per photo. **Cancel** keeps the photos already measured.
2. Marks appear on the thumbnails as the check goes.

The marks:

- **Possibly soft**: little fine detail in the head. The limit is fixed, so photos are not compared with each other. A photo without a clear head is not judged;
- **No subject**: no bird or animal was found;
- **Off subject**: the camera's focus point landed beside the subject.

A thumbnail has room for one mark. **Highlight** in the toolbar colors one kind yellow and shows it on every photo that has it. Press V for the next possibly soft photo. Next to it, the toolbar says how the selected photo's head was judged and where focus landed, in the grid and in zoom.

Results are saved in RawBrowse's cache, so a checked folder shows its marks again until a photo or the model changes. They are not shared with RawCull, which checks bursts instead.
