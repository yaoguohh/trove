# 分发与更新

这一篇管 Trove 怎样签名、发版，以及新版本怎样告诉用户。现行的规则和发版步骤写在 [RELEASE.md](../../RELEASE.md)、[ARCHITECTURE.md](../ARCHITECTURE.md)「发现新版本 → 更新」和 [DESIGN.md](../DESIGN.md)，这里写为什么这样定、放弃过什么。

## 免费分发：ad-hoc 签名、不公证，自动更新靠 Sparkle 自己的签名

- 应用用 ad-hoc 签名，designated requirement 固定为 `identifier "io.github.yaoguohh.trove"`，每次构建的签名身份相同：Sparkle 的签名一致性检查能通过，macOS 也会保留辅助功能授权。
- 自动更新用 Sparkle 的 EdDSA 签名 appcast，与 Apple 公证无关。appcast 作为 GitHub Release 的附件发布，`SUFeedURL` 指向 `releases/latest/download/appcast.xml`，不提交进仓库。
- 产物是 dmg，内含通用二进制（Apple Silicon 与 Intel），最低 macOS 14。
- 正式发版只由推送标签触发 CI，构建号取 CI 的 `run_number`：Sparkle 比较 `CFBundleVersion` 判断有没有更新，构建号必须每次递增。
- 本地打包默认也用 ad-hoc 签名，只有显式设置 `TROVE_CODESIGN_IDENTITY` 才换证书：从钥匙串里自动挑证书签出的包，designated requirement 和正式版不同，会丢掉辅助功能授权。
- 用户首次启动要手动放行一次，之后的更新由 Sparkle 静默安装。
- 硬约束，破坏任何一条，已安装的用户就收不到更新（详见 RELEASE.md）：
  - 不改 bundle id 和 designated requirement，不退回裸的 `--sign -`；
  - 发布过 `SUPublicEDKey` 以后不能去掉它，每条 appcast 都带 `sparkle:edSignature`；
  - 不开 Hardened Runtime，它会挡住 Sparkle 框架加载；
  - 不用 `codesign --deep`，它会弄坏 Sparkle 内嵌 XPC 服务的签名。

- **为什么**：Trove 没有付费的 Apple 开发者账号，不能用 Developer ID 签名和公证，但仍需要可靠的自动更新。原生开源的 macOS 工具（Maccy、Ice、Rectangle、Stats）也是这样分发的。
- **放弃的方案**：
  - Developer ID 签名加公证：需要每年付费的账号。好处是首次启动不用在系统设置里「仍要打开」。
  - 把 appcast 提交进仓库：每次发版都要回写主分支；Release 附件的固定地址做到了同样的事。
- **什么时候重新考虑**：开通 Apple 开发者账号时，改用 Developer ID 签名并公证（可以加 Hardened Runtime）。designated requirement 随之变化，需要一个过渡版本。
- **来源**：[0001](archive/0001-free-distribution.md)（2026-06-03、2026-06-13）

## 定时检查发现的新版本由 Trove 提醒，不让 Sparkle 弹窗

- `UpdaterController` 通过 Sparkle 标准用户驱动的委托声明支持温和提醒（gentle reminders）。定时检查发现的新版本一律不让 Sparkle 显示，刚启动时也一样；用户手动检查照常由 Sparkle 显示结果。
- Trove 把它记成提醒（`UpdateReminder`，不依赖 Sparkle，有不连网的单元测试）：状态菜单页头出现「↑ 更新」胶囊，菜单栏图标右上角加一个圆点。点胶囊由 Sparkle 把等着的这次更新调到最前；页脚「检查更新」照旧。
- 用户看到 Sparkle 的更新窗口，或这次更新结束（装好、跳过、以后再说、出错），提醒就清掉。
- 胶囊是 `ControlButtonStyle` 主按钮的胶囊形，有提醒时是状态菜单里唯一的 ember（见 [visual.md](visual.md)）；圆点用模板色，理由见 DESIGN「菜单栏图标」。
- 更新会话挂着等用户时，Sparkle 不再定时检查，直到用户处理。
- 胶囊和录制快捷键时录制框的 ember 外框可能同时出现。录制是用户手上正在做的事，不另做处理。

- **为什么**：
  - Trove 默认只在菜单栏运行，对 Sparkle 来说是后台应用。Sparkle 默认直接弹更新窗口：刚启动时会激活 Trove、把窗口放到最前，Trove 随登录启动时尤其打断人；其他时候窗口在别的应用后面，用户常常看不到。
  - 后台应用不实现温和提醒，Sparkle 会在日志里报警告。
  - 圆点：只在状态菜单里提醒时，左键只开关面板，平时不右键的用户可能很久才发现新版本；重画菜单栏图标时加上了。
- **放弃的方案**：
  - 刚启动时仍交给 Sparkle 弹窗（Sparkle 文档示例的做法）：开机就弹更新窗口正是要避免的打断。
  - 提醒一直留到这次更新结束：用户看过更新窗口以后，胶囊还挂着 ember 就成了重复提醒；窗口还开着的话，页脚「检查更新」也能把它调回最前。
  - 系统通知：要多申请一次通知权限，而且会在通知中心堆积。
  - 胶囊用实心 ember 或 ember 淡底：违反暖色不铺底的按钮规则（见 visual.md）。
- **什么时候重新考虑**：Sparkle 温和提醒的委托接口变化时（现在以 Sparkle 2.9.2 为准）。
- **来源**：[0023](archive/0023-update-reminder.md)（2026-12-03；菜单栏圆点 2026-12-04）

## 变更记录

| 日期 | 改了什么 | 来源 |
|---|---|---|
| 2026-06-03 | 免费分发：ad-hoc 签名、不公证、Sparkle 自动更新；推送标签发版，产物从 zip 改为 dmg | [0001](archive/0001-free-distribution.md) |
| 2026-06-13 | 改名 Trove，定下 bundle id | [0001](archive/0001-free-distribution.md) |
| 2026-11-13 | 发布通用二进制；本地打包默认 ad-hoc，不再从钥匙串自动挑证书 | [0001](archive/0001-free-distribution.md) |
| 2026-12-03 | 定时检查发现的新版本不弹 Sparkle 窗口，状态菜单页头出现「↑ 更新」 | [0023](archive/0023-update-reminder.md) |
| 2026-12-04 | 有新版本时菜单栏图标也加一个圆点 | [0023](archive/0023-update-reminder.md) |
