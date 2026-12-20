# Drive downloads in BloomBox 5.0

- `BloomBoxStoreIndex.swift`: `resolveDriveURL(_:) -> URL` recognizes HTTPS binary-file links from `drive.google.com` and `docs.google.com`. It keeps the resource key, leaves direct URLs and explicit folder URLs unchanged, and does not rewrite Google Docs documents.
- `BloomBoxMiniDownload.swift`: both a Drive link supplied by the catalog and a link tapped from the mini browser enter the existing native confirmation and progress screen. No WebKit download delegate, clipboard read, or independent installer is added.
- `BloomBoxPublicFetch.swift`: the public-HTTPS downloader requests the resolved URL. It checks each redirect, requires a real attachment name, rejects HTML, and hands the completed file to the existing ROM extractor or app reviewer.
- `BloomBoxStoreStudio.swift`: pasting or editing a file link shows whether Drive is recognized. Drafts and catalog JSON keep the original link, so the browser fallback still works.
- Curated BloomBox and Accretion entries go through the same sheet without losing package identity or publisher digest checks.

Drive links still require public sharing and can fail when restricted, removed or out of quota. The original page can be opened explicitly. The direct endpoint is a web compatibility route, not the Drive OAuth API.

## Resolver examples

With `ID = 1abc_DEF-234567890`, let `D` be `https://drive.usercontent.google.com/download?id=1abc_DEF-234567890&export=download&confirm=t`.

| Input | Expected |
| --- | --- |
| `https://drive.google.com/file/d/1abc_DEF-234567890/view` | `D` |
| `https://drive.google.com/file/d/1abc_DEF-234567890/view?pli=1&usp=sharing` | `D` |
| `https://docs.google.com/open?id=1abc_DEF-234567890&usp=sharing` | `D` |
| `https://drive.google.com/uc?id=1abc_DEF-234567890&resourcekey=0-AbC_1` | `D&resourcekey=0-AbC_1` |
| `https://drive.google.com/drive/folders/1abc_DEF-234567890` | Unchanged |

Run `python3 Tests/drive-rom/run.py` for conversion, unchanged/loop prevention, attachment, error and streaming fixtures, and `python3 Tests/native-store/routes.py` for source route checks. Test a public archive and a restricted file on an iPhone before releasing.
