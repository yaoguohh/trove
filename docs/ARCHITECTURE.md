# 架构说明

Trove 是一个 macOS 菜单栏应用：后台轮询系统剪贴板，把每次复制存成一条 **Clip**；用户按快捷键唤出
**面板**，选中一张卡片后把它粘贴回原来所在的应用。整个应用是一个 SwiftPM 可执行目标，外部依赖有两个：
Sparkle（自动更新）和 PermissionFlow（辅助功能授权引导）。

本文讲模块怎样划分、状态归谁、两条主流程怎样走、数据怎样落盘。做过的取舍及其理由见[决定记录](adr/README.md)，
视觉规范见 [DESIGN.md](DESIGN.md)，开发与提交约定见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 术语

| 词 | 含义 |
|---|---|
| Clipboard | 只指 macOS 的系统剪贴板（`NSPasteboard`）。 |
| Clip | Trove 存下的一条内容（文本或图片），类型 `Clip`。 |
| 卡片（Card） | Clip 在面板上的样子，类型 `ClipCard`。 |
| 面板（Panel） | 快捷键唤出的悬浮窗，类型 `PanelController`、`PanelView`、`PanelWindow`。 |
| Peek | 在面板里按空格（搜索框有字时按 ⌘Y）弹出的气泡，只看一眼，选中一变就关。 |
| Inspector | 点击 Peek 或右键「预览」打开的独立窗口，可以选中文字、并排比较。 |
| 置顶（Pin）、收藏板（Pinboard） | 两件互不影响的事：置顶的 Clip 排在最前，收藏板把 Clip 分组。置顶的和收藏板里的都是保留的（`Clip.isKept`），不会被淘汰。 |
| Sidecar | 存在 `history.json` 之外的文件：图片、缩略图、超长文本。 |
| 内容身份（content hash） | 判定"两条是不是同一内容"的唯一依据，见下文"不变量"。 |
| 粘贴目标 | 唤出面板时位于最前面的应用及其焦点元素，粘贴要送回这里；Trove 自己在最前面时，是之前所在的应用（决定见[粘贴](adr/paste.md)）。 |

## 模块

源码在 `Sources/Trove/` 下按职责分为 16 个目录，测试在 `Tests/TroveTests/` 下用同样的目录。界面文案在
`Sources/Trove/Localization/`（每种语言一个 `.lproj`），SwiftPM 把它打成资源包 `Trove_Trove.bundle`，代码用
`bundle: .module` 读取；`AppInfo.language` 是这个资源包选中的语言。

| 目录 | 职责 | 主要类型 |
|---|---|---|
| `Support/` | 被各处引用的基础设施：设置、登录项、日志、版本信息、权限、路径、键码 | `AppSettings`、`LoginItem`、`Log`、`AppInfo`、`AccessibilityPermission`、`ClipboardAccessPermission`、`FolderAccessPermission`、`AppPaths`、`KeyCode`、`HotKeyShortcut` |
| `Model/` | 数据模型与纯规则 | `Clip`、`ClipKind`、`Pinboard` |
| `Storage/` | 历史的唯一来源与落盘 | `ClipStore`、`ClipFiles`、`HistoryPersistence`、`HistoryWriter`、`ImageFiles`、`ImageCache`、`ClipSearch` |
| `Capture/` | 监听系统剪贴板和截图文件夹，决定收不收、收成什么；识别图片里的文字 | `ClipboardMonitor`、`PasteboardIngest`、`ScreenshotWatcher`、`ScreenshotFolder`、`FolderEvents`、`ImageIngest`、`SourceApplication`、`ImageTextIndexer`、`ImageTextRecognizer` |
| `Paste/` | 把 Clip 写回剪贴板并送进粘贴目标 | `ClipPasteboard`、`PasteExecutor`、`PasteTargetSnapshot`、`PasteDestination` |
| `Hotkey/` | 全局快捷键的注册与录制 | `HotKeyManager`、`ShortcutRecorder` |
| `Panel/` | 面板窗口、键盘路由、滚动方向、搜索与筛选、收藏板条、空状态、面板关闭以后的提示 | `PanelController`、`PanelView`、`PanelViewModel`、`PanelKeyboard`、`PanelKeyEvent`、`PanelScrollAxis`、`PanelWheelScroller`、`PinboardStrip`、`PanelEmptyState`、`PanelLayout`、`CopiedNotice`、`NoticeWindow` |
| `Card/` | 卡片及其内容、拖拽、回声 | `ClipCard`、`CardMetrics`、`CardRenameButton`、`CardDragSurface`、`CardEcho` |
| `Peek/` | 空格弹出的气泡 | `PeekController`、`PeekView` |
| `Inspector/` | 独立的检查窗口及其内容判定 | `InspectorController`、`InspectorRenderer`、`InspectorViews`、`EditingShortcuts` |
| `Links/` | 链接卡片的标题与图标 | `LinkMetadataProvider`、`LinkAddressGuard`、`HTMLHead`、`LinkCardText`、`Favicon` |
| `SourceApp/` | 来源应用的图标，取不到时的身份色与首字母 | `SourceAppIconProvider`、`SourceAppStyle` |
| `Design/` | 视觉令牌与共用的视觉组件 | `Theme`、`ThemeModifiers`、`ToolbarIconButtonStyle`、`Toast`、`Hovering`（悬停状态，组件样张能从外面打开）、`TextLines`、`InkBand`（一行字按哪一带居中）、`PinboardColor`、`ImageUnavailableView`、`AppIconImage`、`TroveMark`（应用图标和菜单栏图标共用的图形） |
| `Welcome/` | 欢迎窗口与权限引导 | `WelcomeController`、`WelcomeView`、`PermissionStatus`、`PermissionGuide`、`TryItProgress` |
| `Install/` | 从安装包里打开时装进「应用程序」，让先打开的 Trove 退出 | `AppInstaller`、`RunningCopies`、`InstallAlert` |
| `App/` | 组合根、菜单栏图标、状态菜单、自动更新 | `AppDelegate`、`MenuBarIcon`、`StatusMenuController`、`StatusMenuView`、`OpenAtLogin`、`UpdaterController`、`UpdateReminder` |

### 依赖方向

```
App ──────────────▶ 其余所有目录（组合根，没有目录引用它）
Panel ────────────▶ Card、Peek、Inspector、Paste、Storage、Model、Design
Card ─────────────▶ Storage、Model、Design、Links、SourceApp（面板的组成部分，可引用 PanelFocus、RenameTarget）
Peek ─────────────▶ Inspector、Storage、Model、Design（面板的组成部分，可引用 PanelViewModel）
Inspector ────────▶ Storage、Model、Design
Paste ────────────▶ Capture（告知自己写回）、Storage、Model
Capture ──────────▶ Storage、Model
Storage ──────────▶ Model
Links、SourceApp、Hotkey ─▶ Support、Design、Model
Welcome ──────────▶ Design
所有目录 ─────────▶ Support
```

新增代码时守住两条：Storage 和 Model 不引用任何界面目录；只有 App 可以把模块装配在一起。

## 状态归属

所有可变状态都在 `@MainActor` 上，每份状态只有一个所有者。

| 状态 | 所有者 | 说明 |
|---|---|---|
| 历史（全部 Clip 与收藏板） | `ClipStore` | 唯一来源；维护显示顺序；所有增删改都经过它。全新安装时建一个「收藏」（`seedDefaultPinboard`），建没建过记在 `AppSettings`，不写进 history.json |
| 删除撤销栈 | `ClipStore` | 仅在内存，最多 25 条，不落盘 |
| 文件位置、全文读取 | `ClipFiles`（由 `ClipStore` 持有并注入） | 视图经 `@Environment(\.clipFiles)` 拿到，AppKit 控制器经构造参数拿到 |
| 搜索词、筛选（类型、收藏板）、选中、重命名中的卡片和收藏板、删除后的撤销提示 | `PanelViewModel` | 筛选结果和为什么为空（`emptyReason`）每次变化只算一次并缓存；面板隐藏期间不跟随历史，唤出时重算。选中总是显示着的卡：选中的卡离开列表时，落到同一位置的卡；置顶和「收藏到」经它来做：置顶后列表跟着卡走，收到卡的收藏板标签接住它 |
| 面板是否显示、Peek、Inspector 窗口 | `PanelController` | 面板上的窗口级动作（粘贴、复制、预览）也由它执行；面板内容隐藏时保留，不重建（决定见[面板](adr/panel.md)） |
| 粘贴目标 | `ClipPasteboard` | 唤出面板前记下，用一次即清 |
| 用户设置 | `AppSettings.shared` | 视图直接绑定；`AppDelegate` 订阅快捷键、「在 Dock 显示图标」和「记录截图文件」的变化 |
| 是否暂停记录 | `ClipboardMonitor`（`isPaused`） | 不存盘，每次启动都在记录；状态菜单的开关和 ⌥ 点菜单栏图标都改它，`AppDelegate` 订阅它让菜单栏图标变淡（决定见[捕获与存储](adr/capture-and-storage.md)） |
| 截图文件夹能不能访问 | `ScreenshotWatcher`（`accessDenied`） | 「记录截图文件」开着、又没暂停时才读文件夹；读不了就停下，`AppDelegate` 把开关退回关，状态菜单提示一次（决定见[捕获与存储](adr/capture-and-storage.md)） |
| 是否登录时打开 | 系统登录项（`LoginItem`，即 `SMAppService.mainApp`） | 不在 `AppSettings`；状态菜单打开时读一次（`OpenAtLogin`），点开关后再读一次（决定见[菜单栏与设置](adr/menu-bar-and-settings.md)） |
| 快捷键是否注册成功 | `HotKeyManager` | 状态菜单打开时读取 |
| 有没有新版本等着用户（「↑ 更新」、菜单栏图标的圆点） | `UpdaterController`（`UpdateReminder`） | 只有 Sparkle 经用户驱动委托改它；状态菜单打开时读一次；变了就通知 `AppDelegate`，给菜单栏图标加上或去掉圆点（决定见[分发与更新](adr/distribution.md)） |
| 两项权限的实时状态 | `PermissionStatus`（由 `WelcomeController` 持有） | 欢迎窗口打开期间每秒读一次；状态菜单打开时自己读一次 |
| 欢迎窗口「试一试」两步的进度 | `TryItProgress`（由 `WelcomeController` 持有） | `AppDelegate` 报告历史是否为空、面板每次唤出；Welcome 不引用 Storage 和 Panel，也拿不到复制的内容 |
| 授权引导浮窗 | `PermissionGuide` | 引导期间每秒检查是否已授权，授权后收起浮窗 |

## 主流程

### 打开 Trove → 开始运行

1. `AppInstaller.needsInstalling` 看 Trove 是不是在只读的地方运行（安装包映像，或系统隔离刚下载的应用的位置）。不是就直接到第 3 步。
2. 是就问要不要装进「应用程序」。装：先打开的 Trove 退出，新的一份替换进去并打开，这一份退出。暂不安装：
   这一份退出。没装成时提示改用拖的，就地运行。那里是同名的别的应用时不替换，说明以后退出。
3. `RunningCopies.quitEarlier` 让先打开的 Trove 退出，等它存完，才读历史、开始记录。同时只有一份在写
   `history.json`（决定见[分发与更新](adr/distribution.md)）。
4. 已在运行时再打开一次，系统只通知正在运行的那份，它弹出状态菜单（决定见[菜单栏与设置](adr/menu-bar-and-settings.md)）。

### 复制 → 入库

1. `ClipboardMonitor` 每 0.5 秒比较一次 `changeCount`，没变就什么都不做。
2. 变了就读类型列表，交给纯函数 `PasteboardIngest.decide`：先按类型跳过密码管理器（concealed）和
   文本扩展工具（transient）写的内容——这时还没读过内容；再决定收文本还是收图片（文本优先，文本只是
   图片地址时才收图片）。
3. 文本：`ClipStore.add(text:)` 计算内容身份；已有同样内容就把那张卡移到最前，否则新建。超过 2 万
   字符的文本把全文写进 `texts/` 下的 sidecar，`history.json` 只留前缀。
4. 图片：在后台任务里转成 PNG（`ImageIngest`：PNG 原样保留，TIFF 转码时带上分辨率、方向和色彩描述，
   Retina 截图因此仍是像素数一半的点数）、写文件并生成缩略图（`ImageFiles`），算出 PNG 字节的
   哈希，再回到主线程交给 `ClipStore.addPreparedImage`。
5. 存成文件的截图不经过剪贴板。「记录截图文件」打开时，`ScreenshotWatcher` 在截图文件夹有变化时读一遍，把带系统
   截图标记的新图片照第 4 步存下（决定见[捕获与存储](adr/capture-and-storage.md)）。
6. `ClipStore` 每次变更只发布一次 `items`，去抖 0.3 秒后由 `HistoryWriter` 在串行队列里写盘。
7. `ImageTextIndexer` 订阅 `items`，把还没识别过的图片一张一张交给 `ImageTextRecognizer`，最近复制的先来，结果经
   `ClipStore.setRecognizedText` 存进 `recognizedText`，供搜索用。卡片不等它，先显示出来（决定见
   [捕获与存储](adr/capture-and-storage.md)）。

### 唤出 → 粘贴

1. 快捷键（Carbon `RegisterEventHotKey`）或左键点菜单栏图标触发 `AppDelegate.togglePanel`。
2. `ClipPasteboard.rememberTarget()` 记下当前最前面的应用和它的焦点元素（粘贴目标）。最前面的是 Trove 自己时
   （状态菜单或检查器激活了它），取它记着的、之前最后一个被激活的别的应用（决定见[粘贴](adr/paste.md)）。
3. `PanelController.show()` 以不抢激活的方式显示面板（`.nonactivatingPanel`），粘贴目标仍是活动应用。
   工具栏右端写明回车去向，由纯函数 `PasteDestination.resolve` 按权限和目标算出，粘贴时也按它走。
   面板内容一直挂着，`PanelViewModel.prepareForShow()` 在禁用动画的事务里重置搜索、选中和滚动位置；
   窗口淡入，内容由图层动画弹入。
4. 键盘事件由面板窗口级的本地监听统一接收，经纯函数 `PanelKeyEvent.decode` 与
   `PanelKeyboard.intent` 决定意图，`PanelController.handleKey` 执行；可打印字符交给搜索框；搜索框有字时，
   方向键和删除键按光标的位置分给文字或卡片（决定见[面板](adr/panel.md)）。Esc 一次只退
   一层：收起预览 → 清搜索文字 → 清类型词元 → 退出收藏板 → 关面板，前面几层都没有了才关面板。搜索在当前
   筛选里找：选了收藏板就只搜这个收藏板，选了类型再按类型缩小。
5. 回车或点击卡片：面板立即隐藏，`ClipPasteboard.paste` 把内容写回剪贴板（并告知 `ClipboardMonitor`
   这是自己写的），再由 `PasteExecutor` 送进粘贴目标：目标仍在前台时只抬它的前窗并合成 ⌘V；目标不在前台
   时先用辅助功能接口插入并读回核对，没写进去再走 ⌘V（决定见[粘贴](adr/paste.md)）。
6. 没有辅助功能权限时只复制，`ClipPasteboard.onPasted` 把结果告诉 `AppDelegate`，由它打开欢迎窗口
   （每次启动最多一次），从那里进入授权引导（决定见[菜单栏与设置](adr/menu-bar-and-settings.md)）。没有目标或目标应用已经退出时也只复制，不盲发 ⌘V。
   只复制而没有弹欢迎窗口时，面板原来的位置出现「已复制，按 ⌘V 粘贴」（`CopiedNotice`，决定见[面板](adr/panel.md)）；⌘C 和
   右键「复制」之后是「已复制」。

### 发现新版本 → 更新

1. Sparkle 按默认间隔在后台检查 appcast（`SUEnableAutomaticChecks`）。开发构建没有 appcast 配置，这条流程
   不会发生。
2. 定时检查发现新版本时，Sparkle 的标准用户驱动问委托要不要自己显示。`UpdaterController` 一律不要（温和
   提醒），把版本号记进 `UpdateReminder`；Sparkle 不弹窗，这次更新会话挂着等用户。
3. 状态菜单打开时读这份提醒，页头出现「↑ 更新」。点它或页脚「检查更新」都调用 Sparkle 的
   `checkForUpdates`：有更新在等时，Sparkle 把这次更新的窗口调到最前；否则做一次手动检查。
4. 更新窗口到了最前（用户看到了），或这次更新结束（装好、跳过、以后再说、出错），提醒清掉。用户手动检查
   发现的新版本由 Sparkle 直接显示，不记提醒。

## 并发

- 状态只在主线程（`@MainActor`）上改。项目开启 Swift 6 语言模式。
- 耗时工作放到 `Task.detached`，只把 `Sendable` 的结果带回主线程：图片编码、链接抓取、
  链接缓存清理。
- 阻塞调用不占用协作线程池：DNS 解析（`getaddrinfo`）、图片文字识别（Vision）、读截图文件夹（第一次要等用户
  回答系统的询问）放到 GCD 队列。
- 写盘由 `HistoryWriter` 串行化：去抖写入只有在其后没有新的写入请求时才落盘，退出时的 `flush`
  同步写入并让所有未完成的写入作废。

## 数据与文件

| 位置 | 内容 |
|---|---|
| `~/Library/Application Support/Trove/history.json` | 全部 Clip 与收藏板，包括图片里识别出的文字，带 `version` 字段 |
| `…/Trove/images/` | 图片原样的 PNG（`<id>.png`）与缩略图（`<id>.thumb.png`，原图够小时就是原图本身） |
| `…/Trove/texts/` | 超过 2 万字符的全文（`<id>.txt`） |
| `~/Library/Caches/Trove/link-metadata/` | 链接标题与图标的缓存，可随时删除 |
| `UserDefaults`（`io.github.yaoguohh.trove`） | 设置，键名集中在 `AppSettings.Key` |
| 系统登录项 | 是否登录时打开，由系统保管，Trove 不另存（决定见[菜单栏与设置](adr/menu-bar-and-settings.md)） |

`history.json` 的格式版本记录在 `StoreDocument.currentVersion`，旧版本在解码时迁移（见
`Clip.init(from:)`），加载后写回一次。读不出（权限、I/O 错误）时本次运行不写盘，解不开时先备份成
`history.corrupt-*.json` 再从空历史开始。启动时清掉 `images/`、`texts/` 里没有任何 Clip 引用的文件。

## 不变量

- **一份内容一张卡**：`contentHash` 是唯一的去重依据——文本取去掉首尾空白后的 SHA-256，图片取 PNG
  字节的 SHA-256。新增、撤销删除都按它去重；没有身份的旧图片不参与去重。
- **显示顺序**：置顶的在前，其余按复制时间从新到旧；每次变更后由 `ClipStore` 重新确立，读者不排序。收藏板、
  类型筛选和搜索结果都是这个顺序里筛出来的一部分，收藏板里同样是置顶的在前。
- **先落盘再引用**：sidecar 写成功之后，Clip 才进入历史；崩溃最多留下孤儿文件，不会留下指向不存在
  文件的引用。
- **收藏板引用都有效**：Clip 的 `pinboardID` 只指向现有的收藏板。删除收藏板、撤销删除时清掉指向已删收藏板的
  引用；读入历史时也清一遍（手改过的文件、旧版本留下的），清过就写回一次。
- **删除可撤销**：删除时不删文件，直到它被挤出撤销栈；清空历史和淘汰超出上限的 Clip 时才真正删文件。
- **保留的不会被淘汰**：置顶的和收藏板里的 Clip（`Clip.isKept`）不会被淘汰，也不计入历史上限（决定见[历史与收藏板](adr/history-and-pinboards.md)），
  清空历史也保留它们。置顶和收藏板互不影响：只有既没置顶、又不在收藏板里，Clip 才会按时间淘汰。删除收藏板只解散分组，
  其中的 Clip 置顶保持原样（决定见[历史与收藏板](adr/history-and-pinboards.md)）。
- **自己写回的不再入库**：`ClipPasteboard` 每次写剪贴板后都调用 `ClipboardMonitor.acknowledgeOwnWrite()`。
- **大内容不拖慢界面**：展示和搜索只处理有上限的文字（`Clip.excerptCap`、`ClipSearch.scanCap`、`Clip.recognizedTextCap`），
  检查窗口最多排版 256 KB（`InspectorController.textBudget`）。

## 测试

纯判断都抽成了纯函数并有单元测试：`PanelKeyboard.intent`、`PanelKeyEvent.decode`、`PanelScrollAxis`、
`PanelWheel.forwardNotches`、`PasteboardIngest.decide`、`ScreenshotFolder`、`ImageTextRecognizer.tiles`、
`ImageTextIndexer.next`、`ClipSearch.filter`、`ClipSearch.normalized`、`LinkCardText.make`、`InspectorRenderer`、
`EditingShortcuts`、`ImageFit`、`LinkAddressGuard`、`HTMLHead`、`PasteExecutor.triesAccessibilityFirst`、
`PasteDestination.resolve`、`CardNumbering`、`Theme.Motion`（减弱动态效果开、关时各给出什么）、
`WelcomeController.showsAtLaunch`、`WelcomeView.showsTryIt`、`TryItProgress`、`CopiedNotice.afterPaste`、`UpdateReminder`、
`InkBand`、`ClipCard.accessibilityDescription`。Esc 的分层另由 `PanelControllerTests` 在真实面板上
经 `handleKey` 一层一层按过去验证。存储相关测试用 `TestSupport` 里的
`makeTempStore()`，每个 store 有自己的临时根目录，sidecar、启动清理、淘汰删文件都真实
运行，不会碰到用户数据。
