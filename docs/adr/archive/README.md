# 编号 ADR（存档）

2026-10-30 到 2026-12-08 写的 38 篇编号 ADR，原文存放在这里，不再修改。2026-12-08 起按主题合并成现行的决定记录，
见[上一级](../README.md)；各主题每条决定的「来源」和「变更记录」指向这里的原文。下面是当时的索引和写法说明。

| 编号 | 决定 |
|---|---|
| [0001](0001-free-distribution.md) | 免费分发：ad-hoc 签名、不公证、Sparkle 自动更新 |
| [0002](0002-dark-only-anthracite.md) | 视觉：只有深色，anthracite 令牌，Theme 是唯一来源 |
| [0003](0003-non-activating-panel.md) | 面板：不抢激活的悬浮面板，按键在窗口级统一路由 |
| [0004](0004-paste-strategy.md) | 粘贴：先用辅助功能直接插入，其次只抬前窗，最后合成 ⌘V（已被 0013 取代） |
| [0005](0005-storage.md) | 存储：单个 JSON 文档加 sidecar 文件，按内容身份去重 |
| [0006](0006-capture-rules.md) | 捕获：轮询 changeCount，文本优先，敏感内容在读取前跳过 |
| [0007](0007-link-previews.md) | 链接预览：自行抓取页面头部，默认关闭 |
| [0008](0008-menu-bar-only.md) | 默认只在菜单栏运行 |
| [0009](0009-status-menu.md) | 设置放在状态菜单里，状态菜单是无边框面板 |
| [0010](0010-undoable-delete.md) | 删除可撤销，清空历史需要确认 |
| [0011](0011-peek-and-inspector.md) | 预览分两种：一次性的 Peek 和独立的 Inspector；单个链接交给浏览器 |
| [0012](0012-unmount-hidden-panel.md) | 面板隐藏时卸载内容，释放原图缓存（已被 0015 取代） |
| [0013](0013-paste-keystroke-first.md) | 粘贴：目标在前台时直接发 ⌘V，辅助功能插入只在目标不在前台时用，并读回核对 |
| [0014](0014-permission-guide.md) | 权限引导：欢迎窗口加 PermissionFlow 拖拽浮窗，不再弹系统授权框 |
| [0015](0015-keep-panel-mounted.md) | 面板内容常驻：隐藏时不卸载，弹入动画交给 Core Animation，卡片时间不再逐秒刷新 |
| [0016](0016-panel-spacing.md) | 面板间距：一个内边距贯穿四边和工具栏下方，工具栏控件统一高度 |
| [0017](0017-align-by-visible-edges.md) | 对齐按看得见的边：图标看中线、文字看起点，用测量脚本验收 |
| [0018](0018-glass-tint.md) | 玻璃加底色：面板对标 Tern 窗口玻璃（64%），状态菜单对标 Tern 菜单（88%） |
| [0019](0019-card-meta-row.md) | 卡片去掉卡头色带和底栏，信息并成顶部一行；卡片改用玻璃 |
| [0020](0020-card-sizes.md) | 卡片按屏幕分小、中、大三档，每档单独设计，字号沿 macOS 字号档位 |
| [0021](0021-delete-pinboard-keeps-pins.md) | 删除收藏板只解散分组，其中的内容仍然置顶；非空时先确认（已被 0025 取代） |
| [0022](0022-accent-for-now.md) | 强调色只给「此刻」：按钮改中性底、主按钮只把字改成 ember，暖色不铺底，字号进令牌 |
| [0023](0023-update-reminder.md) | 新版本在状态菜单里提醒：定时检查不弹 Sparkle 窗口，页头出现「↑ 更新」 |
| [0024](0024-card-names-source-app.md) | 卡片没改过名时显示来源应用名，去掉左上角的来源光晕 |
| [0025](0025-pins-and-pinboards-apart.md) | 收藏和置顶分开：收藏板只管分组，置顶只管排序，两者都让内容不被淘汰 |
| [0026](0026-open-at-login.md) | 登录时打开直接读写系统登录项，Trove 不另存一份 |
| [0027](0027-pause-recording.md) | 暂停记录：手动开关，不跨重启 |
| [0028](0028-paste-target-when-trove-is-in-front.md) | 粘贴目标：Trove 在前台时取之前所在的应用，没有目标只复制，工具栏写明回车去向 |
| [0029](0029-reduce-motion-keeps-fades.md) | 减弱动态效果：只去位移和缩放，保留淡变 |
| [0030](0030-copied-notice.md) | 面板关闭以后的「已复制」提示，按时间消失 |
| [0031](0031-latin-x-height-centering.md) | 以小写为主的西文按 x 高那一带居中，整行上移；按显示的文字判定，判定只有一处 |
| [0032](0032-cap-counts-plain-history.md) | 历史上限只算普通历史，置顶的和收藏板里的不计入 |
| [0033](0033-peek-hint-on-hover.md) | Peek 气泡的展开提示悬停时才出现，浮在右上角，不占一列 |
| [0034](0034-login-item-not-found-is-off.md) | 登录项报 `notFound` 时按「关」显示，开发版改看是不是在 `.app` 里运行 |
| [0035](0035-status-menu-opaque-card.md) | 状态菜单改成不透明的 card：分组凹进，线条和行尾控件压暗 |
| [0036](0036-vivid-identity-hues.md) | 身份色提高彩度：色相照旧，彩度拉到 0.125–0.16 |
| [0037](0037-component-sheet.md) | 组件样张：正式组件离屏画成本地 HTML 页，设计流程写进规范，令牌规则由测试守住 |
| [0038](0038-link-card-icon-column.md) | 链接卡片：网站图标和来源图标排成一列，标题和正文一样大，网站图标按图标判断要不要底板 |

## 新增一篇

文件名 `NNNN-短横线-英文.md`，编号顺延，结构如下：

```
# NNNN 决定的一句话

- 状态：提议 / 已采纳 / 已被 NNNN 取代
- 日期：
- 依据：相关提交

## 背景
## 决定
## 放弃的方案
## 后果
## 什么时候重新考虑
```

改变已采纳的决定时新写一篇，并把旧的那篇状态改为"已被 NNNN 取代"，不要改写旧篇的正文。
