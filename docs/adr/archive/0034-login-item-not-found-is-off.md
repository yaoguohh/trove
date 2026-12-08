# 0034 登录项报 `notFound` 时按「关」显示，开发版改看是不是在 `.app` 里运行

- 状态：已采纳（取代 [0026](0026-open-at-login.md) 里"系统报 `notFound` 时整行不显示""判断只看系统报的状态"和
  "`SystemLoginItem` 遇到 `notFound` 时直接抛错"三条）
- 日期：2026-12-05
- 依据：用户 2026-12-05 在本机装的 1.5.1-dev 里找不到「登录时打开」；状态语义以 Apple 技术支持在开发者论坛的
  答复为准（thread 719862）

## 背景

- ADR 0026 把 `notFound` 当成"不在 `.app` 里运行"：开发版和测试进程报这个，于是这时整行不显示，
  `SystemLoginItem` 也不往下调系统。
- 实际上 `notFound` 只表示系统还没见过这一项。没注册过的正式版也报它；注册再注销以后才变成 `notRegistered`。
- 结果是从来没打开过这一项的用户看不到这一行，也就打不开。0026 只量过开发版的状态，没在安装后的应用里读过。

## 决定

- 在 `.app` 里运行时，`notFound` 和 `notRegistered` 一样按「关」显示：开关关着，点了就注册。
- 是不是开发版改为看 Trove 是不是从 `.app` 里运行（`Bundle.main.bundleURL` 的扩展名）。不在 `.app` 里时，状态是
  `unavailable`，整行不显示，`register()`、`unregister()` 直接抛错，不问系统，开发版和测试进程仍然改不了这台机器的登录项。
- 系统状态到 `LoginItemStatus` 的对应写成 `LoginItemStatus(_: SMAppService.Status)`，单独测。和系统打交道的仍然
  只有 `SystemLoginItem`。

## 放弃的方案

- **`notFound` 时先注册再注销一次，让状态变成 `notRegistered`**：只为读一个状态去改系统的登录项，还可能在用户没点的
  时候弹出系统的「已添加登录项」通知。
- **`notFound` 时显示「需要在「登录项」里允许」**：系统设置里没有 Trove 这一项，用户去了也无处可允许。

## 后果

- 正式版第一次打开状态菜单就能看到关着的开关。
- 用户在系统设置里用「−」删掉 Trove 以后，状态可能回到 `notFound` 或 `notRegistered`，两种都显示关着的开关。
- 开发版（`swift run`）仍然看不到这一行，和以前一样。

## 什么时候重新考虑

- Apple 让 `SMAppService` 能区分"不在应用里"和"没注册过"。
