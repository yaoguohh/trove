# Trove

[English](README.md) · **中文**

[![Release](https://github.com/yaoguohh/trove/actions/workflows/release.yml/badge.svg)](https://github.com/yaoguohh/trove/actions/workflows/release.yml)
[![Latest release](https://img.shields.io/github/v/release/yaoguohh/trove)](https://github.com/yaoguohh/trove/releases/latest)
[![License: MIT](https://img.shields.io/github/license/yaoguohh/trove)](LICENSE)
![Platform: macOS 14+, Apple Silicon and Intel](https://img.shields.io/badge/platform-macOS%2014%2B%20%C2%B7%20Apple%20Silicon%20%2B%20Intel-blue)

Trove 是一个本地优先的 macOS 剪贴板管理器——键盘优先的悬浮面板,以可视卡片呈现剪贴历史,
用 Swift / AppKit + SwiftUI 原生构建。

## 功能

- 菜单栏应用,默认不占 Dock 图标
- 横向时间线展示剪贴历史(文本、链接、图片、代码、邮箱)
- **键盘优先**:搜索框**常驻聚焦**,打字即过滤;←/→ 切卡、回车粘贴——无需点击,首字母不丢
- **搜图片里的文字**:复制的截图、照片,用里面的字就能搜到,由系统自带的文字识别在本机完成
- 全局快捷键(默认 `⇧⌘V`),可直接在菜单栏菜单里重新录制
- **空格**弹出快速预览气泡(搜索框有字时空格照常输入,用 `⌘Y` 预览);右键「预览」打开可置顶的自适应大窗口
- **富检查窗口**:文本可原生选中(⌘C / 右键复制)、JSON 美化展示;单个 URL 直接用默认浏览器打开
- **⌘Z 恢复刚删除的剪贴**——多级撤销
- 大剪贴优雅处理——展示与搜索始终流畅,超大内容溢出到 sidecar 文件
- **重命名**:在卡片头部行内改名(自定义名也可搜索)
- **置顶**让内容排在最前,**收藏板**(各有自己的颜色)给内容分组;两者互不影响,置顶的和收藏板里的都不会被清理
- 收藏板可以像桌面图标一样拖拽排序;在 **⋯** 菜单或卡片的「收藏到」里新建,建好直接在标签上命名
- Dock 风格半透明玻璃面板,单一深色 anthracite 配色:一个强调色、三级表面、发丝线描边
- 右键菜单栏图标弹出紧凑菜单——快捷键、链接预览、在 Dock 显示图标、登录时打开、记录截图文件、暂停记录全部内联(不再有独立偏好窗口)
- **收录存成文件的截图**(`⇧⌘3`、`⇧⌘4`):默认关闭,在菜单栏菜单里打开「记录截图文件」;文件留在原处
- 链接标题 + favicon 预览,带本地元数据缓存(默认关闭,在菜单栏菜单里打开「链接预览」;抓取会让链接所在网站知道你复制了它)
- 通过 [Sparkle](https://sparkle-project.org) 应用内自动更新
- 第一次打开有欢迎窗口;授权辅助功能时由 [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow) 引导,把 Trove 的图标拖进系统设置的列表即可。授权以后,窗口里的「试一试」带你走一遍:复制一段文字,再在那个应用里按快捷键
- `⌘C` 或右键「复制」以后,在面板原来的位置提示「已复制」;回车只能复制时提示「已复制，按 ⌘V 粘贴」
- 历史默认保留 500 条内容(`defaults write io.github.yaoguohh.trove Trove.maxItems 1000` 可改,范围 50 到 5000),置顶的和收藏板里的不算在内,也不会被淘汰

## 键盘操作

`⇧⌘V` 唤出后,全程键盘:

| 按键 | 动作 |
|---|---|
| *打字* | 过滤历史(搜索框常驻聚焦) |
| `←` / `→` | 切换选中卡片;搜索时在第一张卡上按 `←`,光标进到文字里,这时左右键移动光标,回到末尾再按 `→` 又切换卡片 |
| `⌘←` / `⌘→` | 按屏翻页 |
| `回车` | 粘贴选中项;工具栏右端写明会粘到哪(「粘贴到 [图标] 备忘录 ↩」,没有辅助功能权限时是「只复制 ↩」) |
| `空格` | 搜索框为空时,快速预览选中卡片的气泡;有字时照常输入空格 |
| `⌘Y` | 快速预览选中卡片,搜索时也能用 |
| `⌘C` | 只复制选中项,不粘贴(搜索框里选中了文字时照常复制文字) |
| `⌘P` | 置顶或取消置顶选中卡片 |
| `⌘R` | 重命名选中卡片 |
| `⌘1`–`⌘9` | 粘贴对应序号的卡片:按住 `⌘`,视野里的卡片会显示序号 |
| `⌦` / `⌘⌫` | 删除选中卡片(光标在搜索文字里时删文字) |
| `⌘Z` | 恢复刚删除的内容(搜索框为空时,或面板提示「撤销」时) |
| `⌫` | 搜索框为空时清除类型 |
| `Esc` | 一次退一层:收起预览 → 清空搜索 → 清除类型 → 退出收藏板 → 关闭面板 |

鼠标:左键点菜单栏图标打开或关闭面板,右键打开菜单,按住 ⌥ 点它暂停或恢复记录(暂停时图标变淡)。鼠标滚轮往下滚向后翻(不受「自然滚动」设置影响),触控板上下、左右滑动也能翻看卡片。悬停卡片出现 **✎ 重命名**按钮;右键卡片 **复制 / 预览 / 重命名 / 置顶 / 收藏到 / 删除**(卡片在收藏板里时,「收藏到」里有「移出收藏板」),右键收藏板 **重命名 / 颜色 / 删除收藏板**。把卡片拖出可将内容拖放进其它 App。

## 安装

从 [Releases](https://github.com/yaoguohh/trove/releases) 页面下载最新的 `Trove.dmg`,
打开后把 `Trove.app` 拖进「应用程序」文件夹。

### 首次启动(重要)

Trove 目前**未经 Apple 公证**(暂无付费开发者账号),所以首次启动会被 macOS Gatekeeper 拦截。
这是**一次性**的:

1. 双击 `Trove.app`——macOS 提示「无法打开」。
2. 打开**系统设置 → 隐私与安全性**,滚到安全性区域,点 Trove 旁边的**「仍要打开」**,
   输入密码确认。

(终端方式:`xattr -dr com.apple.quarantine /Applications/Trove.app`)

放行这一次之后,**之后的更新不会再被 Gatekeeper 拦下**——Sparkle 通过自己的连接下载更新、
不带隔离属性。

Trove 需要两项权限。第一次打开时,欢迎窗口会列出这两项及其状态;缺任何一项时,菜单栏菜单里会出现
提示行:

- **辅助功能**(macOS 27 起叫**设备控制和数据访问**,在系统设置 → 隐私与安全性中):通过模拟 `⌘V`
  把你选中的内容放进你原先所在的应用。没有这项权限时,选中内容只会复制到剪贴板。点欢迎窗口里的
  「授权」(或菜单里的「开启自动粘贴」)会打开那一页,旁边浮出一个小窗口,把 Trove 的图标拖进列表即可。
- **从其他App粘贴**(macOS 15.4 起,在系统设置 → 隐私与安全性中):在这里允许 Trove,否则 Trove
  每次记录复制前系统都会先询问;被拒绝时什么都记不下来。菜单里的「允许访问剪贴板」会直接打开那一页。

打开「记录截图文件」时,系统还会问一次能不能访问存截图的文件夹(默认是桌面)。

## 隐私

所有内容都留在你的 Mac 上。

- **记录什么**:你复制的文本和图片,以及复制来源的应用名;打开「记录截图文件」后,还有新存下的截图,
  那个文件夹里的其他文件不会打开。标记为隐藏或临时的内容——密码管理器、
  文本扩展工具写的——在读取之前就被跳过。图片里的文字也在本机识别并存下来,供搜索用。
- **存在哪里**:`~/Library/Application Support/Trove/`,包括 `history.json`,以及存图片和超大文本的
  `images/`、`texts/`。文件没有加密。删除一条内容后,它的文件会保留到撤销记录(25 次删除)
  翻过去为止;**清空历史**会一次删掉所有未置顶、也不在收藏板里的内容及其文件。
- **联网**:只有两种情况。*检查更新*(Sparkle)向 GitHub 询问有没有新版本。*链接预览*默认关闭,
  打开后会抓取复制链接的网页标题和图标——请求前会去掉查询参数和锚点,但网站仍会知道这个链接被
  复制过;令牌在路径里的一次性链接可能因此失效。预览缓存在 `~/Library/Caches/Trove/`。
- **彻底清除**:退出 Trove,删掉 `~/Library/Application Support/Trove/` 和 `~/Library/Caches/Trove/`。

## 更新

Trove 会在后台自动检查更新,也可通过**菜单栏 →「检查更新」**手动检查,基于 Sparkle 的
EdDSA 签名 appcast(独立于 Apple 公证)。后台检查发现新版本时不会弹窗:菜单栏图标多一个圆点,菜单栏
菜单(右键点图标)顶部出现**「↑ 更新」**,点它查看这次更新。

## 从源码构建

```bash
swift build
swift test
```

在本地跑出完整功能的方法见 [docs/CONTRIBUTING.md](docs/CONTRIBUTING.md),代码组织见
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 打包签名 `.app`

```bash
bash scripts/package-app.sh        # → .build/Trove.app
```

环境变量(本地开发均可省略):

| 变量 | 用途 |
|---|---|
| `TROVE_SU_PUBLIC_KEY` | Sparkle EdDSA **公钥** → Info.plist 的 `SUPublicEDKey`(发布构建必需) |
| `TROVE_SU_FEED_URL` | appcast 地址 → `SUFeedURL`(默认指向最新 GitHub Release 里的 `appcast.xml`) |
| `TROVE_CODESIGN_IDENTITY` | 真实签名身份;不设置时用 ad-hoc 签名 |
| `TROVE_MARKETING_VERSION` / `TROVE_BUILD_VERSION` | 版本号与构建号;默认取最新标签加 `-dev` 和提交数 |

产物是通用二进制(Apple Silicon 与 Intel)。

## 发布

完整的维护者操作手册见 [RELEASE.md](RELEASE.md)(一次性 Sparkle 密钥设置、每次发布的
构建 → appcast → GitHub Release 步骤,以及绝不能破坏的硬约束)。

## 许可证

[MIT](LICENSE) © 2026 yaoguohh
