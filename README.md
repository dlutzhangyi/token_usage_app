# DeepSeek 用量（iOS App）

在 iPhone 上查看 [platform.deepseek.com/usage](https://platform.deepseek.com/usage) 里的余额、Token 用量与账单信息。

原生 SwiftUI 编写，最低支持 iOS 17，仅个人使用，不上架 App Store。

## 功能

- **登录**：App 内嵌官方登录页（WKWebView），用手机号验证码 / 扫码 / 密码正常登录后自动提取 `userToken` 并存入钥匙串，不保存密码、不经过第三方服务器。
- **总览**：总余额（充值 / 赠送）、今日消费、今日 Token 与请求数、本月用量迷你趋势、最近 7 天费用。
- **用量**：7 天 / 14 天 / 30 天 / 按月切换（最近 12 个月），每日 Token 堆叠柱状图（缓存命中 / 缓存未命中 / 输出）、每日费用柱状图，按模型 / 按 API Key 占比，点击某天查看分时、按模型、按 Key 明细。
- **账单**：本月支出与充值、充值 / 赠送筛选、按月份分组的账单记录。
- **设置**：账号信息、清除缓存、Face ID 解锁、版本信息、退出登录。
- **桌面小组件**：中号、小号主屏组件和锁屏矩形组件，显示余额、今日消费、本月 Token 与近 7 天趋势。
- **本地缓存**：断网时展示上次数据并标注更新时间；Widget 读取 App Group 共享缓存。
- **只读**：只调用查询接口，不会创建 / 删除 API Key，也不会发起充值或支付。

> 全部数据直接从 `platform.deepseek.com` 获取，不经过任何第三方服务器。登录凭证只保存在本机钥匙串（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）。

## 界面截图

截图来自模拟器 Demo 数据（`-demo 1` 启动参数），不是真实账号数据：

| 登录 | 总览 | 用量 |
|---|---|---|
| ![登录](screenshots/login.png) | ![总览](screenshots/overview.png) | ![用量](screenshots/usage.png) |

| 账单 | 设置 | 单日明细 |
|---|---|---|
| ![账单](screenshots/billing.png) | ![设置](screenshots/settings.png) | ![明细](screenshots/detail.png) |

设计预览稿在 `design/mockup.html`（HTML 静态稿）。

## 目录结构

```
DeepSeekUsage/
  App/            入口、AppModel（状态 / 缓存 / 刷新 / 锁屏）、RootView
  Core/           数据模型、网络客户端、解析器、聚合逻辑、Keychain、共享存储、格式化
  Components/     卡片、分段控件、图表小组件等通用 UI
  Features/       Login / Overview / Usage / Billing / Settings
  Resources/      Assets.xcassets（App 图标、主题色）
DeepSeekUsageWidget/   小组件扩展
DeepSeekUsageTests/    单元测试（解析 / 聚合 / 网络 / 分段）
Config/          Info.plist 与 entitlements（App Group）
DeepSeekUsage.xcodeproj   Xcode 工程（已直接包含，无需生成）
project.yml      可选的 XcodeGen 配置（仅用于重新生成工程，当前构建不依赖它）
design/mockup.html       视觉设计稿
dist/DeepSeekUsage-unsigned.ipa   本地构建的未签名 IPA
screenshots/     模拟器验证截图
```

## 环境与构建

已验证环境：macOS 13.7.5（Intel）、Xcode 15.2、iPhone 15 模拟器（iOS 17.2）。

```bash
# 模拟器构建并运行
open DeepSeekUsage.xcodeproj
# 选择 scheme "DeepSeekUsage" 和任意 iOS 17+ 模拟器，Cmd+R

# 命令行构建模拟器版本
xcodebuild -project DeepSeekUsage.xcodeproj -scheme DeepSeekUsage \
  -configuration Debug -destination 'platform=iOS Simulator,name=iPhone 15,OS=17.2' \
  -derivedDataPath build build

# 运行单元测试（32 个，覆盖解析 / 聚合 / 请求头 / 401 / 风控 / 日边界对齐 / 30 天分段 / 小时桶）
xcodebuild -project DeepSeekUsage.xcodeproj -scheme DeepSeekUsage \
  -destination 'platform=iOS Simulator,name=iPhone 15,OS=17.2' \
  -derivedDataPath build test

# 构建真机未签名 IPA（已生成在 dist/DeepSeekUsage-unsigned.ipa）
xcodebuild -project DeepSeekUsage.xcodeproj -scheme DeepSeekUsage \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  -derivedDataPath build-device CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" build
```

### 关于 iOS 27

- 工程最低部署版本为 **iOS 17.0**，只使用公开框架（SwiftUI / WidgetKit / WebKit / LocalAuthentication / Security），没有私有 API 和已废弃的启动配置，**可以在 iOS 27 上运行**。
- 本机构建产物为 `arm64`、`minos 17.0`、`sdk 17.2`。
- **需要在真机上确认**：这台机器只有 Xcode 15.2（Intel + macOS 13），无法直接连接 iOS 27 真机调试，也无法在真机上实测。如果 iOS 27 对旧 SDK 构建的安装包有限制，用新版 Xcode 打开同一工程重新构建即可，源码不需要改动。

### 安装到 iPhone（免费签名）

`dist/DeepSeekUsage-unsigned.ipa` 是未签名包，用 Sideloadly 或 AltStore 在自己电脑上用 Apple ID 签名安装：

1. 电脑安装 [Sideloadly](https://sideloadly.io/)（或 AltStore / SideStore）。
2. 连接 iPhone，拖入 `dist/DeepSeekUsage-unsigned.ipa`，填 Apple ID，点击 Start。
3. 首次安装后在 iPhone「设置 → 通用 → VPN 与设备管理」信任对应开发者证书。
4. 免费 Apple ID 的签名 7 天后过期，需要重新签名安装（Sideloadly / AltStore 可自动续签）。

**小组件与 App Group**：App 和 Widget 通过 App Group `group.com.dlutzhangyi.deepseekusage` 共享缓存。签名时请保留该 entitlement（Sideloadly 默认会处理；若工具提示 App Groups 或签名后小组件不显示数据，说明该免费签名没有带上 App Group，此时主 App 仍可正常使用，小组件会显示「打开 App 刷新」）。如果小组件一直不更新，先打开一次 App 刷新数据，再重新添加小组件。

## 登录与使用

1. 首次打开点击「登录 DeepSeek 账号」，弹出官方登录页后按平时习惯完成登录（推荐手机号验证码）。
2. 登录成功后 App 会自动校验凭证、关闭登录页并加载数据。
3. 凭证失效（接口返回 401 / 40002 / 40003）时会自动退回登录页并提示重新登录。
4. 如在登录页看到「访问受限（HTTP 429）」或「无法打开官方登录页」：这是官方站点对当前网络的限流或网络不通，切换到 Wi‑Fi / 蜂窝网络后点「重新加载」即可。**本开发环境访问官方登录页返回 HTTP 429**，所以真实账号登录和真实数据字段需要在你的手机上验证；若真实接口返回结构与预期不一致，通常只需调整 `DeepSeekUsage/Core/DeepSeekParsing.swift`。

## 使用的接口（只读，网页端私有接口）

| 数据 | 接口 |
|---|---|
| 账号信息（校验登录） | `GET /auth-api/v0/users/current` |
| 余额 / 累计消费 | `GET /api/v0/users/get_user_summary` |
| Token 用量（按 Key、模型、小时） | `GET /api/v0/usage/by_api_key/amount?start=&end=&tz=` |
| 费用（按 Key、模型、小时） | `GET /api/v0/usage/by_api_key/cost?start=&end=&tz=` |
| 充值 / 赠送账单 | `GET /auth-api/v0/users/get_all_invoice` |

- 请求头带 `Authorization: Bearer <userToken>`、`x-app-version: 20240425.0`、`Origin`、`Referer`。
- 用量接口要求 `start`/`end` 必须按 `tz` 的本地日边界对齐（`end` 不含）、`tz` 为东为正的偏移秒数（如 GMT+8 为 `28800`）、单次范围最多 30 天；客户端已自动对齐并切段，跨月 31 天会拆成 30+1 两个请求。
- 分时明细使用 `bucket=3600` 单独查询；平台只保留最近两天的分时数据，更早日期展示当日汇总与按模型 / 按 API Key 明细。
- 这些是网页控制台的内部接口而非官方开放 API，官方前端改版时可能变动；所有字段解析集中在 `DeepSeekParsing.swift`，并有 fixture 单元测试。

## 安全与隐私

- 只保存 DeepSeek 登录凭证到 Keychain；不保存账号密码。
- 所有请求直连 `platform.deepseek.com`，没有中转服务、埋点或分析 SDK。
- App 内只做只读查询，不包含任何写操作（充值、改 Key、删除等）。
- 缓存保存在 App 沙盒 Application Support；小组件快照保存在 App Group。退出登录会清除 Keychain 凭证、缓存与小组件数据。
- 可选 Face ID / 锁屏密码解锁（设置页开启，使用系统 `LocalAuthentication`，无面容时自动退化为设备密码；未设置密码的设备不会把用户锁在外面）。

## 调试 / 演示模式

仅 Debug 构建生效（`#if DEBUG`，Release 包不包含示例数据）：

```bash
# 用示例数据直接进入主界面（不请求网络）
xcrun simctl launch booted com.dlutzhangyi.deepseekusage -demo 1

# 指定启动的 Tab：overview / usage / billing / settings
xcrun simctl launch booted com.dlutzhangyi.deepseekusage -demo 1 -tab usage

# 打开用量页时自动弹出当天明细
xcrun simctl launch booted com.dlutzhangyi.deepseekusage -demo 1 -tab usage -detail 1

# 自动弹出官方登录 Sheet（用于检查 WKWebView）
xcrun simctl launch booted com.dlutzhangyi.deepseekusage -showLogin 1
```

## 已知限制

- 网页接口不是官方开放 API，字段 / 状态值可能随平台改版变化；账单状态和支付渠道已有兜底映射，未知值会原样展示。
- 平台只返回充值 / 赠送流水，没有官方发票下载接口。
- 用量「按月」目前只提供最近 12 个月，单次范围超过 31 天会自动分段。
- 小组件显示的是 App 最近一次刷新写入的缓存快照；App 刷新后会立即重载，否则按 30 分钟时间线刷新。小组件不会在后台自行调用接口。
- 未做 App Store 上架适配（使用私有网页接口并涉及 DeepSeek 名称，仅适合个人侧载）。
