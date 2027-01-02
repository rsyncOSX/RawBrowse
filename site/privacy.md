---
title: Privacy
nav_order: 4
---

# Privacy
{: .no_toc }

## On this page
{: .no_toc .text-delta }

- TOC
{:toc}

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

## Where RawBrowse stores data

| What | Where |
|---|---|
| Settings, favorites and folder access | `~/Library/Containers/no.blogspot.RawBrowse/Data/Library/Application Support/RawBrowse/` |
| AI models | Same folder, under `AI-models/` |
| Thumbnail, preview, mask and eye-state caches | `~/Library/Containers/no.blogspot.RawBrowse/Data/Library/Caches/RawBrowse/` |
| CLIP indexes | A hidden `.clipbench` folder inside each indexed folder |
| RAW 9 adjustments | `<photo>.rawcull-raw9.json` next to each edited photo |
| Exports | Wherever you save them |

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
