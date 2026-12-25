# Incognito Island

**Exclude selected files from Finder Recents while keeping them accessible at their original paths.**

Drag a file or folder to the island at the top of your Mac’s screen. The app moves the original into an adjacent `.noindex` folder and leaves a link at its old path. You can still open it there after quitting the app; drag it out of the island to restore it in place.

[Download 3.4 for Apple silicon](https://github.com/coconut45666-sudo/IncognitoIsland/releases/download/v3.4/IncognitoIsland-3.4-arm64.zip) · [Checksum and release notes](https://github.com/coconut45666-sudo/IncognitoIsland/releases/tag/v3.4) · [Build from source](#build-from-source) · [简体中文](README.zh-CN.md)

**macOS 14+** · The download is ad hoc signed and has no Apple notarization. macOS may block it. [Apple’s guidance](https://support.apple.com/en-us/102445)

<img src="docs/images/overview.png" width="744" alt="Incognito Island at the top of the screen. Coast.jpg sits alongside other excluded files and folders. Search and filters are above, restore controls below.">

[Watch the notch expand](docs/images/notch.gif) · [Select several items](docs/images/selection.png) · [View the locked panel](docs/images/locked.png)

## Try it with Coast.jpg

**Keep the `.noindex` folder. It holds the originals.** This changes Spotlight indexing. Files stay unencrypted and anyone with access to the old path can still open them. Keep independent backups.

1. **Open the island.** Unzip the download, move `Incognito Island.app` to Applications and launch it. Click the menu bar icon on any supported Mac, or hold the lower edge of the notch for three seconds.
2. **Drop a test file.** Save a disposable copy of [Coast.jpg](https://raw.githubusercontent.com/coconut45666-sudo/MY-AI-Skills/main/anchor/examples/photo-page/coast.jpg) in a local, unsynced folder. Open it once, close it, then drag it from Finder onto the panel. You can also click **+**. The move takes effect immediately.
3. **Check both places.** Open the photo from its usual folder. After Spotlight refreshes, check Finder’s **Recents**. Other apps may keep their own histories.
4. **Restore it.** Drag it outside the panel or choose **Restore in Place**. It returns to the original path wherever you release it. Press **Esc** mid-drag to cancel.

**Restore all items before uninstalling, downgrading or changing Macs.**

## Where the original goes

```text
Photos/
├── Coast.jpg  →  IncognitoIsland.noindex/Coast.jpg
└── IncognitoIsland.noindex/
    └── Coast.jpg
```

There’s one photo. The old path becomes a relative symbolic link to the original on the same volume. Finder’s sidebar stays as it was.

<details>
<summary><b>Folders, sync services and restore conflicts</b></summary>

- Leave the links, managed folders and their parents in place. Editors that replace links on save can break the arrangement. Avoid cloud or external drives that cannot preserve symbolic links, extended attributes and atomic swaps.
- A folder moves as a unit. New files added through its original path go into that folder. Previously excluded children keep their own rules after you restore the parent.
- If a name is occupied or a file’s identity changed, the app stops that restore. Keep both items and check **Details**.
- The restore journal at `~/Library/Application Support/local.guilan.Recents/NativeRules.plist` records original paths locally. The app has no upload service.

</details>

<details>
<summary><b>Controls, languages and Touch ID</b></summary>

- **Find and open.** Press **⌘F** to search names and paths. Filter by type. Double-click in normal mode to open, or right-click for **Show in Finder**.
- **Select.** Use **Multi-Select**, drag a box, Command-click or Shift-click. Outside the search field, **⌘A** selects all results and **⇧⌘A** clears them.
- **Customize.** Under **… → Press Duration**, choose 1, 1.5, 2 or 3 seconds. **Enable Finder Extension** adds **Exclude from Recents** and **Stop Excluding** where available. Check Finder’s Services menu too.
- **Language.** The panel starts in English. The globe switches to Simplified or Traditional Chinese, Japanese, Korean, German, French or Spanish. The choice persists. Keep the app bundle name unchanged for Finder’s localized labels.
- **Touch ID.** The fingerprint icon turns on verification. Closing the panel locks it. Canceling verification closes it. The lock covers names, counts, previews and panel actions only.

</details>

<details>
<summary><b>Upgrading from 3.3 or earlier</b></summary>

Quit the old version first. Keep the existing folders and restore journal. Both older storage names, language preferences and Touch ID settings are recognized. Only new exclusions use `IncognitoIsland.noindex`. Run one version at a time.

</details>

## Build from source

Use an Apple silicon Mac with Xcode Command Line Tools and the macOS 14+ SDK. The Swift app uses system frameworks only.

```sh
git clone https://github.com/coconut45666-sudo/IncognitoIsland.git
cd IncognitoIsland
./test.sh
./build.sh
open .build
```

Unzip `.build/IncognitoIsland-3.4-arm64.zip`. The build checks signatures, extracted contents and translations. Run `ISLAND_OPTIMIZE=1 ./test.sh` for optimized tests or `./render.sh` for sample panels in `.build/Renders`. Live Spotlight behavior and Touch ID hardware need a separate Mac check.
