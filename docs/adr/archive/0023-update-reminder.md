# 0023 新版本在状态菜单里提醒：定时检查不弹 Sparkle 窗口，页头出现「↑ 更新」

- 状态：已采纳（2026-12 起有新版本时菜单栏图标也加一个圆点，见 DESIGN「菜单栏图标」）
- 日期：2026-12-03
- 依据：2026-12 界面审视 C3，用户拍板；接口以 Sparkle 2.9.2 的 `SPUStandardUserDriverDelegate.h` 为准

## 背景

- Trove 默认只在菜单栏运行（ADR 0008），对 Sparkle 来说是后台应用。Sparkle 定时检查发现新版本时，默认直接
  弹出更新窗口：刚启动（更新器启动后几秒内）会把 Trove 激活、窗口放到最前；其他时候把窗口放在别的应用
  后面。前一种打断正在做的事，Trove 随登录启动时尤其如此；后一种用户常常看不到。
- 后台应用不实现温和提醒（gentle reminders）时，Sparkle 会在日志里报一条警告。
- 第 4 批按 magpie 排版重做状态菜单时，在页头「显示 Trove」左边给更新提示留了位置。

## 决定

- `UpdaterController` 作为 Sparkle 标准用户驱动的委托，声明支持温和提醒；定时检查发现的新版本一律由 Trove
  提醒，不让 Sparkle 弹窗，刚启动时也一样（`standardUserDriverShouldHandleShowingScheduledUpdate` 总是返回
  NO）。用户手动检查不经过这一步，Sparkle 照常显示结果。
- 提醒的状态是 `UpdateReminder`，由 `UpdaterController` 持有，不依赖 Sparkle：
  - 定时检查发现新版本、交给 Trove 显示时，记下版本号（`standardUserDriverWillHandleShowingUpdate`）。
  - 用户看到 Sparkle 的更新窗口（`standardUserDriverDidReceiveUserAttentionForUpdate`），或这次更新结束
    （装好、跳过、以后再说、出错：`standardUserDriverWillFinishUpdateSession`）时清掉。
  - 用户手动检查发现的新版本由 Sparkle 直接显示，不记提醒。
- 状态菜单打开时读一次提醒，和权限状态一样；菜单开着时提醒有变化，下次打开才反映。
- 有提醒时，状态菜单页头在「显示 Trove」左边出现「↑ 更新」胶囊。点它调用 Sparkle 的 `checkForUpdates`：
  有更新在等时，Sparkle 把这次更新的窗口调到最前，不重新检查。
- 胶囊用 `ControlButtonStyle` 主按钮的样式，形状做成参数（`.capsule`）：中性半透明底、`Accent.label` 字。
  有提醒时它是整个菜单唯一的 ember，对应 ADR 0022「只给此刻」里的「有新版本」。白色桌面前字的对比度
  5.3:1，悬停 4.8:1，`audit-layout.sh` 量这一项。
- 页脚「v1.3.0 · 检查更新」不变：没有新版本时 Sparkle 照常告诉用户已是最新；有提醒时它和胶囊做同一件事。
- 开发构建（`swift run`）没有 appcast 配置，Sparkle 不会报告更新，页头不出现胶囊，页脚只有版本号。

## 放弃的方案

- **刚启动时仍交给 Sparkle 弹窗**（Sparkle 文档示例的做法：`immediateFocus` 时返回 YES）：Trove 随登录
  启动，开机就弹更新窗口正是要避免的打断。
- **提醒一直留到这次更新结束**：用户点过胶囊、看过更新窗口以后，胶囊还挂着 ember 就成了重复提醒；看过的
  窗口如果还开着，页脚「检查更新」同样能把它调回最前。
- **系统通知**：要多申请一次通知权限，而且会在通知中心堆积。
- **胶囊用实心 ember 或 ember 淡底**：违反 ADR 0022 的按钮规则。

## 后果

- 不打开状态菜单就看不到新版本；左键只开关面板，平时不右键的用户可能很久才发现。
- 一次更新会话挂着等用户时，Sparkle 不再做定时检查，直到用户处理（装好、跳过或以后再说）。
- `UpdaterController` 多了 Sparkle 用户驱动委托这一职责；提醒的状态切换有单元测试，不连网。
- 胶囊和录制快捷键时录制框的 ember 外框可能同时出现。录制是用户手上正在做的事，两处同时出现时不另做处理。

## 什么时候重新考虑

- 用户反映更新装得慢、总是错过新版本时：在菜单栏图标上加提示（重画菜单栏图标时一起考虑）。
- Sparkle 温和提醒的委托接口变化时。
