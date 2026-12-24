# GuiLan

Keep selected files and folders out of **Finder Recents** and open them from their usual paths. Drag a document into the notch before a screen share. Drag it back out when you want Finder to include it again.

[Download GuiLan 3.3 for Apple silicon](https://github.com/coconut45666-sudo/GuiLan/releases/download/v3.3/GuiLan-3.3-arm64.zip) · [Release notes and checksum](https://github.com/coconut45666-sudo/GuiLan/releases/tag/v3.3) · [Build from source](#build-from-source)

<img src="docs/images/overview.png" width="744" alt="GuiLan open at the top of the display, with ten sample files and folders, filters, search and selection controls">

[Watch the notch expand](docs/images/notch.gif) · [See multi-select](docs/images/selection.png) · [See the locked panel](docs/images/locked.png)

## Try it with a sample file

GuiLan runs on Apple silicon with macOS 14 or later. A Mac without a notch can use the menu bar icon. The downloadable build is ad hoc signed and has no Apple notarization. macOS may block it. Review [Apple’s guidance](https://support.apple.com/en-us/102445) or build from source.

1. Unzip the download, move `GuiLan.app` to Applications and launch it. Click its menu bar icon or hold the lower edge of the notch for three seconds.
2. Save and close a sample document. Drag it from Finder into the panel, or click **+** to choose it. Dropping takes effect immediately.
3. Open the document from its usual folder. Check **Recents** in Finder or in Preview’s Open dialog after Spotlight refreshes. The exclusion stays in place when you quit GuiLan.
4. Drag the item outside the panel and release, or choose **Restore in Place**. The original returns to its old path. The pointer location never determines where it goes. Press **Esc** during a drag to cancel.

**Keep the `.noindex` folders. They contain your originals.** Start with a disposable file on a local disk and keep independent backups of important work.

## Where the original goes

For a file named `Notes.pdf`, GuiLan moves the original into a sibling folder on the same volume and leaves a relative symbolic link at the old path.

```text
Documents/
├── Notes.pdf  →  GuiLan.noindex/Notes.pdf
└── GuiLan.noindex/
    └── Notes.pdf
```

This changes what Spotlight can index, which affects the built-in Recents view. GuiLan leaves the Finder sidebar alone. Indexing delays, sync providers and editors that replace a link on save can affect results. Individual apps can keep their own recent-document histories.

- A folder moves as a unit. Files added through its original path join the same folder. Previously excluded children keep their own rules when you restore the parent.
- Leave the links, parent directories and managed folders in place. Some cloud and external drives cannot preserve symbolic links, extended attributes or atomic swaps. Avoid using GuiLan there.
- If the old name is occupied or an item’s identity has changed, GuiLan stops that restore. Preserve both items and check **Details** before retrying.
- The local restore journal at `~/Library/Application Support/local.guilan.Recents/NativeRules.plist` includes original paths. GuiLan has no upload service. **Restore all items before uninstalling, changing Macs or downgrading.** Earlier records remain in their existing folders when you upgrade.

## Controls

| Action | How |
| --- | --- |
| Select several items | Click **Multi-Select**, drag a box, Command-click individual items or Shift-click a range. |
| Select all current results | Press **⌘A** outside the search field. **⇧⌘A** clears the selection. |
| Find a file | Press **⌘F** to search names and paths. Combine search with a type filter. |
| Open an item | Double-click it in normal mode. Right-click for **Show in Finder**. |
| Change the long press | Choose **… → Press Duration** for 1, 1.5, 2 or 3 seconds. |
| Use Finder commands | Choose **… → Enable Finder Extension**. Where available, use **Exclude from Recents** or **Stop Excluding**. Finder’s Services menu offers another route. |

### Language

GuiLan starts in English. Click the globe in the open panel or choose **… → Language**. Choose English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French or Spanish. The change applies immediately and persists across launches. Search results and selections stay in place. System dialogs and the macOS Services menu can follow the system language.

### Optional Touch ID

Click the fingerprint icon to enable verification. Each time the panel closes, it locks again. Canceling authentication closes it. A locked panel conceals filenames, counts and previews and blocks file actions.

**Touch ID protects the GuiLan interface only.** Files stay unencrypted. Anyone with access to the original path can still open them.

## Build from source

Use an Apple silicon Mac with the Xcode Command Line Tools and a macOS 14 or newer SDK. The scripts use Swift, AppKit, SwiftUI and system frameworks. No third-party packages are required.

```sh
git clone https://github.com/coconut45666-sudo/GuiLan.git
cd GuiLan
./test.sh
./build.sh
open .build
```

Unzip `.build/GuiLan-3.3-arm64.zip` to run your build. The build script checks the signatures, extracts the archive, compares its contents and loads every language from the packaged resources of all three components.

`GUILAN_OPTIMIZE=1 ./test.sh` runs the tests with optimization. The tests use temporary fixtures for file exchanges, legacy records, selection, authentication state and language switching. `./render.sh` generates the example panels and animation under `.build/Renders` using synthetic files. Touch ID hardware and live Finder indexing require a separate check on a Mac.
