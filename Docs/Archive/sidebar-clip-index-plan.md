# Sidebar CLIP index redesign — implementation plan

> **Archived.** Implemented in version 1.1.8 (phases 1–4). The current design is described in [Architecture › CLIP indexing and search](../ARCHITECTURE.md#12-clip-indexing-and-search). Since then, the sidebar also lists Home and mounted disks, and "index the whole catalog" suggestions use the outermost favorite.

## Goal

The sidebar is a plain folder tree. Clicking a folder loads its RAW files, as now.
Each row shows the folder's CLIP index status. An index in a folder covers that
folder and every folder below it. Indexing a parent absorbs indexes in its
subfolders, so each folder is covered by exactly one index.

## What exists today

- **Tree:** `SidebarPresentationModel` and `FolderOutlineRow` already render an
  outline with chevrons and lazy child loading (`CatalogStore.loadChildrenIfNeeded`).
- **Presence flag:** `BrowserFolderItem.hasCLIPIndex` is set when a folder is
  listed (`CLIPIndexPaths.containsIndex`, a cheap check for a `.clipbench/*.clipindex`
  file). The row shows a plain "CLIP" badge from it.
- **Index location:** the index always lives in the top-level catalog.
  `FileBrowserViewModel.selectFolder` calls `clip.selectCatalog(catalogAccessURL)`,
  and `catalogAccessURL` is the deepest root catalog containing the selected
  folder. So indexes only appear below a root when a subfolder was also added as
  its own catalog.
- **Status:** `CLIPFeatureModel` validates one directory at a time
  (`validateCatalogCLIPIndex`) and caches the result per directory in
  `catalogCLIPIndexes`. The panel at the top of the sidebar (`SidebarIndexPanel`)
  shows it.
- **Reuse:** `CLIPSearchEngine.synchronize` already keeps an old entry when its
  path, fingerprint and model match, and embeds only new or changed images.

## Decisions

| Topic | Decision |
|---|---|
| Coverage | An index covers its folder and all subfolders. |
| Nested indexes | Indexing a parent absorbs them: their entries are reused, then their `.clipbench` folders are moved to the Trash. |
| Creating under an indexed parent | Not offered. The panel offers "Update \<owner\>" instead. |
| Search scope | Search and Find Similar use the index that covers the selected folder (its whole tree), as today. |
| Status checks *(assumed)* | Badges come from the cheap presence flag when the tree loads. Full validation runs for the index covering the selected folder, and is cached per index. |
| Changed-subfolder marker *(assumed)* | Not in the first version. The amber badge sits on the folder that owns the index. |

The two assumed rows answer the open questions from the mockup; change them before
implementation if you prefer otherwise.

## Phase 1 — index scope model (no UI change)

1. **New `CLIPIndexScope`** (pure functions, `RawBrowse/Features/CLIP/`):
   - `owner(of folderURL:, indexedFolders:) -> URL?` walks from the folder up
     through its ancestors and returns the nearest folder with an index.
   - `nestedIndexDirectories(under directory:) -> [URL]` enumerates subfolders and
     returns those where `CLIPIndexPaths.containsIndex` is true.
2. **`CLIPFeatureModel`:** split today's `catalogURL` into
   - `selectedFolderURL`: the folder shown in the grid;
   - `indexOwnerURL`: from `CLIPIndexScope.owner`, or nil when nothing covers it.

   `clipIndexStatus`, `clipEngine` and search use `indexOwnerURL`. With no owner,
   the status is `.notFound(selectedFolderURL)`.
3. **`startIndexing(directory:)`** replaces `startIndexingSelectedFolder()` and
   takes an explicit target (the owner, the selected folder, or its top-level
   catalog). The security-scope lease stays on the root catalog
   (`catalog.securityScopedURL`).
4. **`FileBrowserViewModel.selectFolder`:** pass the selected folder plus its
   root to `clip`, instead of the root alone.
5. **Status lookup for rows:** add `clip.indexStatus(for ownerURL:) -> CLIPIndexStatus?`,
   read from the existing `catalogCLIPIndexes` cache, so rows can tell
   "up to date" from "needs update" once an index has been validated.

## Phase 2 — sidebar UI

1. **`FolderOutlineRow` badge states**, from `hasCLIPIndex`, the owner and the
   cached status:
   - own index, validated and up to date: green "CLIP";
   - own index, needs update: amber "CLIP · N new" (N = missing + changed);
   - own index, not yet validated: plain "CLIP" (today's badge);
   - covered by an ancestor: small green check, with a help tag naming the owner;
   - top-level catalog with no coverage: dashed "No index";
   - nested folder with no coverage: nothing.
2. **Panel:** move `SidebarIndexPanel` from the top inset to the bottom, above the
   Clear button. Content:
   - covered: status line, "In this folder" or "Inherited from \<path\>",
     image count, last update, **Update index** (when needed, acting on the owner)
     and **Find Similar**;
   - not covered: "No CLIP index", **Create index here** and, for nested folders,
     **Index \<top-level catalog\>**;
   - indexing: folder path, progress and **Cancel indexing** (as today).
3. **Search field** (`BrowserAIWorkspaceView`): placeholder "Search \<owner name\>",
   or a hint to create an index when nothing covers the folder.
4. **Presence updates:** after indexing, set `hasCLIPIndex` true on the target and
   false on absorbed folders (`CatalogStore.setCLIPIndexPresence`).

## Phase 3 — absorbing nested indexes

1. **Before indexing a folder**, collect `CLIPIndexScope.nestedIndexDirectories`.
   If any exist, show a confirmation: "Indexing Photos 2026 replaces 2 indexes in
   its subfolders (Iceland, Birds). They're moved to the Trash." The run starts
   only after confirmation.
2. **`CLIPSearchEngine.synchronize(directory:absorbing:)`**: load each nested index
   with the same model and add its entries to the reuse table. The parent's own
   entries win on conflicts. Existing fingerprint checks still decide reuse, so
   stale entries are re-embedded.
3. **After the parent index is saved**, move each absorbed `.clipbench` folder to
   the Trash (`FileManager.trashItem`), drop its `catalogCLIPIndexes` entry and
   clear its presence flag. A failure to trash one is reported and leaves the
   parent index valid.
4. **Cancellation:** cancelling before the save leaves every nested index in place.

## Phase 4 — settings and docs

1. **Settings › CLIP Indexes** (`CLIPIndexesSettingsTab`): list indexes found in the
   loaded tree rather than one row per root catalog. Keep Create, Update and
   Rebuild acting on the chosen index.
2. **README:** replace "Its top-level folder is the recursive index root" with the
   new coverage rule and the absorb behaviour.

## Tests

- `CLIPIndexScope`: nearest-owner lookup (own index, ancestor, two levels up, none,
  nested roots); nested-index discovery skipping the folder's own index.
- `synchronize(absorbing:)`: entries from a nested index are reused without
  embedding (use the existing fake engine in `CLIPFeatureTests`); a changed file is
  re-embedded; parent entries win on conflict.
- Absorb flow: nested `.clipbench` folders are trashed only after a successful
  save; nothing is trashed after cancellation.
- Row state: each badge state from presence, owner and cached status.
- Panel actions: Update targets the owner; Create is not offered under an indexed
  parent.

## Risks

- **Trash from the sandbox:** `trashItem` should work inside the root catalog's
  security scope, but verify early. Fallback: rename the folder to
  `.clipbench-absorbed-<date>`.
- **Large trees:** finding nested indexes walks the whole folder before indexing.
  `synchronize` already walks it, so the two can share one pass if this is slow.
- **Status for unexpanded folders:** owners above a folder are always loaded when
  the folder is visible, so owner lookup never needs extra disk access.
