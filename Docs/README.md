# RawBrowse documentation

| Document | What it covers |
|---|---|
| [ARCHITECTURE.md](ARCHITECTURE.md) | How RawBrowse works inside: app structure, state ownership, concurrency, the sandbox and folder access, the image pipeline and caches, RAW 9, CLIP search, Find Sharpest (Deep Review), model downloads, storage and testing. Start here before changing the code. |
| [Performance/](Performance/README.md) | The October 2026 performance investigation: plan, reports and raw measurements. |
| [Archive/](#archive) | Design notes for work that is finished. Kept for history; the architecture document describes the current design. |

User-facing documentation is in [site](../site/index.md), published at <https://rsyncosx.github.io/RawBrowse/>. Instructions for publishing AI models are in [ModelAssets/README.md](../ModelAssets/README.md).

## Performance reports

| Report | Topic |
|---|---|
| [Performance/README.md](Performance/README.md) | Plan, decisions and a log of every step |
| [Phases0-2-Evaluation.md](Performance/Phases0-2-Evaluation.md) | Baseline, download progress and coalescing evaluation |
| [Phase4-Browsing-Baseline.md](Performance/Phase4-Browsing-Baseline.md) | Exploratory browsing baseline |
| [Phase4-Parser-Investigation.md](Performance/Phase4-Parser-Investigation.md) | Thumbnail parser round-trip isolation |
| [Phase4-Executor-Candidate.md](Performance/Phase4-Executor-Candidate.md) | Concurrent-executor candidate for the parser |
| [Application-Experiment-Protocol.md](Performance/Application-Experiment-Protocol.md) | How the matched app comparisons were run |
| [Phase4-App-Comparison.md](Performance/Phase4-App-Comparison.md) | Sandboxed app comparison, empty cache |
| [Phase4-App-Warm-Comparison.md](Performance/Phase4-App-Warm-Comparison.md) | Sandboxed app comparison, empty and warm cache |
| [Phase4-Interaction-Validation.md](Performance/Phase4-Interaction-Validation.md) | Interaction checks and the final recommendation (adopted in RawParserKit 1.3.3) |
| [Zoom-JPG-Comparison.md](Performance/Zoom-JPG-Comparison.md) | Zoom JPG browsing comparison |

The `*.json` files next to the reports are the raw results they cite. `Performance/Patches/` holds the parser patch that was reviewed upstream; `Scripts/prepare-parser-app-experiment.py` still uses it.

## Archive

| Document | Status |
|---|---|
| [sidebar-clip-index-plan.md](Archive/sidebar-clip-index-plan.md) | Implemented in 1.1.8: folder-tree sidebar with inherited CLIP indexes |
| [deep-review-enhancements.md](Archive/deep-review-enhancements.md) | Idea list, partly implemented |
