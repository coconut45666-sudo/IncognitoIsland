# 无痕岛 · Incognito Island

**将选中的文件排除出访达的「最近使用」，原路径仍可打开。**

把文件或文件夹拖到 Mac 屏幕上方的无痕岛，应用会将原件移入相邻的 `.noindex` 文件夹，并在原路径留下链接。退出应用后仍可从原路径打开；要还原原件，把它拖出岛即可。

[下载 3.4 版 · Apple 芯片](https://github.com/coconut45666-sudo/IncognitoIsland/releases/download/v3.4/IncognitoIsland-3.4-arm64.zip) · [校验值与发行说明](https://github.com/coconut45666-sudo/IncognitoIsland/releases/tag/v3.4) · [从源码构建](#从源码构建) · [English](README.md)

**需要 macOS 14 或以上版本。** 下载包采用临时签名，未经 Apple 公证，系统可能阻止打开。[查看 Apple 的说明](https://support.apple.com/zh-cn/102445)

<img src="docs/images/overview.png" width="744" alt="屏幕顶部展开的无痕岛。Coast.jpg 和其他已排除的文件一起显示，上方可搜索和筛选，下方可多选和还原。">

[看刘海展开动图](docs/images/notch.gif) · [多选界面](docs/images/selection.png) · [锁定界面](docs/images/locked.png)

## 拿 Coast.jpg 试一次

**请保留 `.noindex` 文件夹，里面放的是原件。** 无痕岛会影响 Spotlight 索引，文件仍未加密。能访问原路径的人依然可以打开文件。重要资料请另行备份。

1. **展开无痕岛。** 解压，把 `Incognito Island.app` 移到「应用程序」并打开。长按刘海下沿三秒，也可以点菜单栏图标。没有刘海的 Mac 同样能用菜单栏。
2. **拖入照片。** 在本机不参与同步的文件夹里保存一份 [Coast.jpg](https://raw.githubusercontent.com/coconut45666-sudo/MY-AI-Skills/main/anchor/examples/photo-page/coast.jpg)，打开一次再关掉。从访达拖进面板，或点 **+** 选择。松手即移动原件。
3. **看两个地方。** 回原文件夹打开照片。等 Spotlight 刷新后，检查访达的「最近使用」。其他应用可能单独保留自己的打开记录。
4. **还原。** 把照片拖出面板，或选「还原到原位置」。无论在哪里松手，原件都回到原路径。拖动中按 **Esc** 可以取消。

**卸载、降级或换 Mac 前，请先还原所有项目。**

## 原件去了哪里

```text
Photos/
├── Coast.jpg  →  IncognitoIsland.noindex/Coast.jpg
└── IncognitoIsland.noindex/
    └── Coast.jpg
```

这里一共只有一张照片。原件移到同一磁盘卷的相邻文件夹，原路径留下一个指向它的相对符号链接。访达侧边栏保持原样。

<details>
<summary><b>文件夹、同步盘和还原冲突</b></summary>

- 请保留链接、受管理的文件夹和上层目录。某些编辑器保存时会替换链接。云盘或外接盘如果不支持符号链接、扩展属性和原子交换，请避免在上面使用无痕岛。
- 文件夹会整体移动。从原路径添加的新文件也会放进这个文件夹。还原父文件夹时，先前单独排除的子项仍按各自的规则处理。
- 原文件名被占用或文件身份发生变化时，无痕岛会暂停该项还原。请保留两份内容，查看「详情」。
- 本地还原记录 `~/Library/Application Support/local.guilan.Recents/NativeRules.plist` 包含原始路径。应用没有上传服务。

</details>

<details>
<summary><b>快捷操作、语言和触控 ID</b></summary>

- **查找和打开。** 按 **⌘F** 搜索名称和路径，也可以按类型筛选。普通模式下双击打开，右键可选「在访达中显示」。
- **多选。** 点「多选」、框选、按住 Command 点选，或用 Shift 连选。焦点离开搜索框后，**⌘A** 全选当前结果，**⇧⌘A** 取消全选。
- **设置。** 在「… → 长按时长」里选 1、1.5、2 或 3 秒。点「启用访达右键菜单」后，可在支持的位置使用「设为无痕」和「取消无痕」，也可查看访达的「服务」菜单。
- **语言。** 面板默认英文，点地球图标即可切换到简体中文、繁体中文、日语、韩语、德语、法语或西班牙语。应用会记住选择。请保留原始应用包名，让访达正常显示本地化名称。
- **触控 ID。** 点指纹图标开启验证，收起即上锁，取消验证会关闭面板。锁定只保护面板中的名称、数量、预览和操作。

</details>

<details>
<summary><b>从 3.3 或更早版本升级</b></summary>

先退出旧版，保留原文件夹和还原记录。新版识别旧的两种目录名，并沿用语言和触控 ID 设置。新增的排除项才会使用 `IncognitoIsland.noindex`。请避免同时运行两个版本。

</details>

## 从源码构建

在 Apple 芯片的 Mac 上准备 Xcode 命令行工具和 macOS 14 或更高版本的 SDK。应用使用 Swift 和系统框架，无需第三方依赖。

```sh
git clone https://github.com/coconut45666-sudo/IncognitoIsland.git
cd IncognitoIsland
./test.sh
./build.sh
open .build
```

解压 `.build/IncognitoIsland-3.4-arm64.zip` 运行。构建脚本会检查签名、解压内容和翻译。用 `ISLAND_OPTIMIZE=1 ./test.sh` 运行优化测试，或用 `./render.sh` 在 `.build/Renders` 下生成示例图。实际的 Spotlight 索引和触控 ID 仍需在 Mac 上单独验证。
