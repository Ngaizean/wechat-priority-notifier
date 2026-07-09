# 当前进度记录

日期：2026-07-07

## 项目状态

微信通知项目已经从纯文档方案推进到可运行的 SwiftPM CLI + SwiftUI 菜单栏 App。当前主线是让菜单栏 App 在日常免打扰/专注模式下稳定运行。

## 最新更新：免打扰 / Focus 通知路径（2026-07-07）

- 菜单栏 App 的 `UserNotificationEmitter` 已把命中规则后的通知设置为 `.timeSensitive`，前台展示选项包含 banner/list/sound。
- `MonitorEngine` 已记录系统通知授权状态和 `timeSensitiveSetting`，设置页可刷新状态并发送“时效性测试通知”。
- 实测发现：`com.apple.developer.usernotifications.time-sensitive` 属于受限 entitlement；ad-hoc 本地签名携带它会被 AMFI 拒绝启动（`restricted entitlements`）。因此默认本地构建不能携带该 entitlement。
- `scripts/build-app.sh` 已改为默认不带受限 entitlement，保证 App 可启动；保留环境变量入口给未来正式签名/授权 profile 使用。
- 当前可用的免打扰方案：允许本 App 通知，并在系统「专注模式」中把 WeChat Priority Notifier 加入允许通知的 App。Time Sensitive 只能作为系统支持时的增强路径，不能作为本地默认依赖。
- 已重新安装并启动 `/Volumes/NZeanData/Users/ngaizean/Applications/WeChatPriorityNotifier.app`。运行日志显示通知授权已通过，但 `timeSensitive=notSupported`，符合本地 ad-hoc 构建预期。

## 已完成

### Step 1：Swift CLI 环境探针

- 已创建 SwiftPM 项目结构。
- 已实现 `wechat-priority-notifier probe`。
- 可检测：
  - macOS 版本
  - WeChat app 路径
  - WeChat bundle id
  - WeChat 版本
  - Notification Center DB 候选路径
  - DB 访问状态

### Step 2：Notification Center DB schema 检查

- 已实现基于 SQLite C API 的只读 schema inspector。
- 已通过 SQLite fixture 测试验证 `app` / `record` 表和列读取。
- 真实 DB schema 读取仍等待 Full Disk Access。

### Step 3：plist payload fixture 解析

- 已实现 `PayloadParser`。
- 已覆盖 XML plist、binary plist、缺失字段、非法数据。
- CLI `parse-fixture` 可解析合成 payload，并默认隐藏 body 内容。

### Step 4：WeChat 事件抽取与校准（含真实校准）

已完成可离线验证的部分：

- `WeChatEventExtractor`：直聊、群聊 fixture 均可抽取为 `WeChatNotificationEvent`。
- `NotificationRecordReader`：可从 SQLite fixture 的 `record.data` 读取 payload。
- `CalibrationStore`：可保存/加载字段映射。
- `CalibrationArgumentParser`：支持 `calibrate save` 参数解析。
- `EventSummaryFormatter`：raw 字段默认 redacted 输出。
- CLI 已支持：
  - `probe latest-wechat --redacted`
  - `calibrate show`
  - `calibrate save`
  - `setup full-disk-access`

真实校准（2026-07-07 完成）：

- Full Disk Access 已授予启动稳定 CLI 的宿主 App。`probe` 显示 Notification Center DB 为 `readable`。
- 真实 WeChat 4.1.5 `record.data` 的通知字段嵌套在 `req` dict 下（`req.titl`/`req.body`/`req.iden`），而非顶层扁平结构。
- 已修复 `PayloadParser`：递归展开嵌套 dict，用点分路径（`req.titl`）作 `rawStringFields` 的 key。
- 已更新默认 mapping 为 `req.*` 前缀。
- `probe latest-wechat --redacted` 现在对 27 条 WeChat 事件全部正确抽取真实 chat/sender/body（redacted 长度）。
- 自测新增 2 项嵌套 payload/extractor 用例，共 23 项全部通过。
- 默认映射即正确，无需 `calibrate save`。
- 详细字段形态见 `research/live-calibration.md`。

### Step 5：规则引擎与去重（2026-07-07 完成）

- `RuleConfig` / `GroupRule` / `BodyDisplayMode`：Codable 规则模型，持久化为 `rules.json`。
- `RuleConfigStore`：保存/加载规则配置，复用 `WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR` 隔离策略。
- `RuleEngine.decide(event:config:)`：纯决策逻辑，优先级 keyword override > 群规则 > 直聊 allowlist；每条决策带 `RuleReason`。
  - 直聊：chatTitle 命中 `directContacts` → notify。
  - 群聊：groupName 命中 `groups[].name` 且（`alwaysNotify` 或 sender 命中 `importantMembers`）→ notify。
  - 关键词：body 命中 `keywords`（大小写不敏感）→ notify（跨所有聊天类型）。
  - 其余 → suppress。
- `DedupeStore`：以 `req.iden` 为主去重键（缺失时回退 record id），持久化 checkpoint，最多保留 512 条，避免重启重放。
- `RuleArgumentParser`：解析 `rules save` 的可重复 flag（`--direct-contact`、`--group name:members:always`、`--keyword`、`--body-mode`）。
- CLI 新增 `rules show / save / dry-run`：
  - `rules dry-run [--redacted]` 对最近 50 条真实 WeChat 事件输出 notify/suppress + reason。
- 自测新增 13 项规则引擎用例（决策各分支、store round-trip、dedupe、参数解析），共 36 项全部通过。
- 实机验证：`rules dry-run --redacted` 对真实记录正确返回 `notify`（allowlisted 联系人）和 `suppress`（空配置）。

### Step 6：重新发出重要通知（2026-07-07 完成）

- `NotificationEmitting` 协议 + `EmittedNotification` 模型：抽象通知发射，便于测试用 `CapturingNotifier` fake。
- `AppleScriptNotifier`：用 `osascript display notification` 弹真实 macOS 通知。选 osascript 而非 `UNUserNotificationCenter`，因为纯 CLI 没有 App bundle。
- `NotificationFormatter.format`：title=联系人名/群名，subtitle=群内发送者，body 依 `bodyDisplayMode`。
- `NotificationCoordinator.process`：完整串联 `extract → dedupe → decide → emit`，返回 outcome + summary。
- CLI 新增 `send-test` 和 `monitor --once [--redacted]`。
- 自测新增 6 项 formatter/coordinator 用例，共 42 项全部通过。
- 实机验证：`monitor --once` 3 条 allowlisted → EMITTED 真实通知、34 suppress；第二次 3 条全部 deduped。

## 当前阻塞点

无代码阻塞。通知链路已验证可用（用户确认免打扰下可收到通知）。

### 关键词增强：屏蔽关键词（2026-07-08 完成）

在原有「接收关键词」（命中即弹通知）基础上，新增「屏蔽关键词」：

- `RuleConfig` 新增 `blockKeywords: [String]` 字段，兼容旧 JSON 解码（缺省为空）。
- `RuleEngine` 决策优先级调整为：**屏蔽关键词 > notifyAll > 接收关键词 > 群规则/直聊 allowlist**。屏蔽优先级最高，即使重要联系人命中屏蔽词也不弹。
- `RuleArgumentParser` 新增 `--block-keyword <text>` flag（可重复）。
- 自测新增 7 项用例（屏蔽穿透联系人、穿透接收关键词、穿透 notifyAll、大小写不敏感、解码兼容、round-trip、参数解析），共 **52 项全部通过**。

典型屏蔽场景：`撤回了一条消息`、`拍了拍`、`领了你的红包` 等系统噪声消息。

### UI 全面美化：卡片化设计（2026-07-08 完成）

设置窗口从原生 Form 重构为自定义卡片化风格：

- 新增可复用组件：`Card`（圆角卡片 + 阴影 + accent 色）、`RemovablePill`（带删除按钮的胶囊标签）、`PillFlow`（自动换行的标签流，基于自定义 `FlowLayout` Layout）、`AddItemRow`（添加输入行）。
- 四个 Tab 全部卡片化：联系人（蓝色 pill）、群规则（群卡片 + 成员 pill）、关键词（接收绿色 / 屏蔽红色 / 测试模式 / 正文显示分段控件）、权限（状态圆点 + 一键打开系统设置）。
- 关键词 Tab 新增「屏蔽关键词」管理区（红色 pill），与「接收关键词」（绿色 pill）并排。
- 菜单栏下拉美化：状态头部带图标、统计区块（已处理/已通知/已屏蔽/已去重四列）、最近通知带 reason 中文标签和群/直聊图标、权限缺失时的内联提示。
- `ConfigStore` 新增便捷 mutator（add/removeDirectContact、add/removeKeyword、add/removeBlockKeyword、addGroup/removeGroup、setNotifyAll、setBodyDisplayMode），UI 代码不再手写 immutable 重构。

### Step 7：菜单栏 App 与设置界面（2026-07-07 完成）

- `WeChatPriorityNotifierApp`（SwiftUI `@main` App）：`MenuBarExtra`（风格 `.menu`）+ `Settings` scene。`LSUIElement=true`，不进 Dock，仅菜单栏。
- `MonitorEngine`（ObservableObject）：每 8 秒轮询，`EnvironmentProbe → NotificationRecordReader → NotificationCoordinator.process`（去重 + 规则 + `UserNotificationEmitter` 发射）。发布状态、最近通知、累计统计。
- `MenuContentView`：状态行（🟢监控中/⏸已暂停）、Start/Stop + 立即轮询、统计（已处理/已通知/已去重）、最近通知列表（点击 `open -b com.tencent.xinWeChat`）、设置…、退出。
- `SettingsWindow`：TabView 四标签——重要联系人（增删）、群规则（name + 成员 + alwaysNotify）、关键词（增删 + 正文显示模式 Picker）、权限（FDA 状态 + 打开系统设置）。所有编辑经 `ConfigStore.update` 即时存 `rules.json`。
- `scripts/build-app.sh`：release 构建 + 手工组装 `.app` bundle（手写 Info.plist），无需 Xcode。装到 `~/Applications/WeChatPriorityNotifier.app`。
- 验证：App 启动成功，🔔 图标出现在菜单栏，进程稳定。完整 DB 读取 + App 内通知需给 `.app` 本体授权 Full Disk Access。
- Core 自测无回归（42 项通过）。

- `NotificationEmitting` 协议 + `EmittedNotification` 模型：抽象通知发射，便于测试用 `CapturingNotifier` fake。
- `AppleScriptNotifier`：用 `osascript display notification` 弹真实 macOS 通知。选 osascript 而非 `UNUserNotificationCenter`，因为纯 CLI 没有 App bundle，无法注册 UN 中心。字符串做了 AppleScript 转义。
- `NotificationFormatter.format`：title=联系人名/群名，subtitle=群内发送者（群聊时），body 依 `bodyDisplayMode`（visible 显示正文 / redacted 显示「收到一条消息」）。
- `NotificationCoordinator.process`：完整串联 `extract → dedupe → decide → emit`，返回每条事件 outcome + summary（evaluated/notified/suppressed/deduped）。
- CLI 新增 `send-test`（手动触发测试通知，不碰真实记录）和 `monitor --once [--redacted]`（单次跑完整链路）。
- 自测新增 6 项 formatter/coordinator 用例（直聊/群聊格式化、emit 仅 notify+新、dedupe、suppress 不 emit、record id 透传），共 42 项全部通过。
- 实机验证：`monitor --once` 对真实记录 3 条 allowlisted → EMITTED 真实通知、34 条 suppress；第二次 `monitor --once` 3 条全部 deduped、0 重发。

待补充的非阻塞事项：

- 真实群聊样本未采集（当前 27 条均为直聊）。群聊是否写入 `req.subt` 仍未知，会影响群规则的颗粒度（群名 allowlist vs 群内特定联系人 allowlist）。规则引擎已支持两种形态，待样本确认后调整默认配置即可。
- 「关闭 WeChat 原生横幕后 DB 是否仍写记录」未做对照测试——这关系到 Step 6 能否实现「抑制非重要」还是只能做「重要消息二次提醒」。

## 当前稳定 CLI

已安装到稳定路径：

```text
~/Applications/WeChatPriorityNotifier/wechat-priority-notifier
```

当前实际路径：

```text
/Volumes/NZeanData/Users/ngaizean/Applications/WeChatPriorityNotifier/wechat-priority-notifier
```

授权后验证命令：

```bash
~/Applications/WeChatPriorityNotifier/wechat-priority-notifier probe latest-wechat --redacted
```

## 测试状态

当前自测命令：

```bash
swift run wechat-priority-notifier-selftest
```

最后验证状态：

- 52 项自测全部通过（新增 7 项屏蔽关键词用例）。
- `swift build` 通过（含 App target）。
- 安装版 CLI 可运行：`probe latest-wechat` 正确抽取字段、`rules save/show` 支持 `--block-keyword`、`rules dry-run` 正确决策、`monitor --once` 完整链路验证通过。
- 菜单栏 App（`./scripts/build-app.sh`）构建成功，卡片化 UI + 屏蔽关键词管理可用，通知链路在免打扰下验证可弹（用户确认）。

说明：当前 Command Line Tools 环境缺少 `XCTest` / `Testing` 模块，因此项目暂用 `wechat-priority-notifier-selftest` 作为自测入口。

## 清理记录

已清理：

- SwiftPM `.build/` 构建缓存，约 465MB，可重新生成。
- scratchpad 根层重复 final/install/probe 日志。
- 误写入真实 Application Support 的测试校准文件已移出并删除，当前真实 `calibration.json` 不存在。

保留：

- 源码、测试、README、设计文档。
- 每个阶段的 `context.md` / `plan.md` / `progress.md`。
- 阶段目录内关键日志，作为实现证据。
