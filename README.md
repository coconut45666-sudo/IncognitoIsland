# Incognito Island

**You open Finder to show a colleague your slides, and Recents shows them a personal photo you opened last night.**

Finder automatically lists files you open in **Recents**, even if you keep work and personal files in separate folders. When a new Finder window opens to Recents, those filenames and thumbnails are on screen before you’ve chosen what to share.

**Incognito Island** lets you use Recents for work and choose which personal files stay off the list. Drag a file or folder onto the island at the top of your screen. You can still open it from its usual location without bringing it back into Recents. Drag it off the island to restore it in place.

[Download Incognito Island 3.4 for Apple silicon](https://github.com/coconut45666-sudo/IncognitoIsland/releases/download/v3.4/IncognitoIsland-3.4-arm64.zip) · [Release notes and checksum](https://github.com/coconut45666-sudo/IncognitoIsland/releases/tag/v3.4) · [Build from source](#build-from-source)

<img src="docs/images/overview.png" width="744" alt="Incognito Island open at the top of the display, with ten sample files and folders, filters, search and selection controls">

[Watch the notch expand](docs/images/notch.gif) · [See multi-select](docs/images/selection.png) · [See the locked panel](docs/images/locked.png)

## Try it with a sample file

Incognito Island runs on Apple silicon with macOS 14 or later. A Mac without a notch can use the menu bar icon. The downloadable build is ad hoc signed and has no Apple notarization. macOS may block it. Review [Apple’s guidance](https://support.apple.com/en-us/102445) or build from source.

1. Unzip the download, move `Incognito Island.app` to Applications and launch it. Click its menu bar icon or hold the lower edge of the notch for three seconds.
2. Save and close a sample document. Drag it from Finder into the panel, or click **+** to choose it. Dropping takes effect immediately.
3. Open the document from its usual folder. Check **Recents** in Finder or in Preview’s Open dialog after Spotlight refreshes. The exclusion stays in place when you quit Incognito Island.
4. Drag the item outside the panel and release, or choose **Restore in Place**. The original returns to its old path. The pointer location never determines where it goes. Press **Esc** during a drag to cancel.

**Keep the `.noindex` folders. They contain your originals.** Start with a disposable file on a local disk and keep independent backups of important work.

## Where the original goes

For a file named `Notes.pdf`, Incognito Island moves the original into a sibling folder on the same volume and leaves a relative symbolic link at the old path.

```text
Documents/
├── Notes.pdf  →  IncognitoIsland.noindex/Notes.pdf
└── IncognitoIsland.noindex/
    └── Notes.pdf
```

This changes what Spotlight can index, which affects the built-in Recents view. Incognito Island leaves the Finder sidebar alone. Indexing delays, sync providers and editors that replace a link on save can affect results. Individual apps can keep their own recent-document histories.

- A folder moves as a unit. Files added through its original path join the same folder. Previously excluded children keep their own rules when you restore the parent.
- Leave the links, parent directories and managed folders in place. Some cloud and external drives cannot preserve symbolic links, extended attributes or atomic swaps. Avoid using Incognito Island there.
- If the old name is occupied or an item’s identity has changed, Incognito Island stops that restore. Preserve both items and check **Details** before retrying.
- The local restore journal at `~/Library/Application Support/local.guilan.Recents/NativeRules.plist` includes original paths. Incognito Island has no upload service. **Restore all items before uninstalling, changing Macs or downgrading.** Existing records stay in their original folders across upgrades.

### Upgrading from 3.3 or earlier

Quit the earlier app before installing this version. Keep its managed folders and restore journal where they are. Incognito Island recognizes both earlier folder names and preserves your previous language and Touch ID settings. Only newly excluded items use `IncognitoIsland.noindex`. Avoid running both versions together.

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

The panel starts in English. Use the globe button or **… → Language** to switch to Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French or Spanish. The island takes a local name in each language. Your selection, search and saved files stay intact, and the app remembers the language when you reopen it.

Finder uses the macOS language for the app name, extension and Services menu. Keep the original app bundle name to let Finder display its translation.

### Optional Touch ID

Click the fingerprint icon to enable verification. Each time the panel closes, it locks again. Canceling authentication closes it. A locked panel conceals filenames, counts and previews and blocks file actions.

**Touch ID protects the island’s controls and previews only.** Files stay unencrypted. Anyone with access to the original path can still open them.

## Build from source

Use an Apple silicon Mac with the Xcode Command Line Tools and a macOS 14 or newer SDK. The scripts use Swift, AppKit, SwiftUI and system frameworks. No third-party packages are required.

```sh
git clone https://github.com/coconut45666-sudo/IncognitoIsland.git
cd IncognitoIsland
./test.sh
./build.sh
open .build
```

Unzip `.build/IncognitoIsland-3.4-arm64.zip` to run your build. The build script checks signatures and extracted contents, then verifies every translated name and string catalog for the app, the launcher and the Finder extension.

`ISLAND_OPTIMIZE=1 ./test.sh` runs the tests with optimization. The tests use temporary files for exclusions, restores, upgrades, selection, authentication state and language switching. `./render.sh` generates the example panels and animation under `.build/Renders` using synthetic files. Touch ID hardware and live Finder indexing require a separate check on a Mac.
