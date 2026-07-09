# 下一阶段计划书

日期：2026-07-07（Step 7 完成后更新）

## 阶段目标

Step 7 菜单栏 App 已完成（构建成功、运行稳定、设置 GUI 就绪）。本阶段进入 Step 8：开机自启动 + 健壮性 + 手动 QA，让 App 达到日常自用稳定度。

## 上一阶段结论

- SwiftUI `MenuBarExtra` App 已可用：菜单栏 🔔 图标、Start/Stop、最近通知、统计、设置窗口（联系人/群/关键词/权限四标签）。
- 构建方式确定：`scripts/build-app.sh`（swiftc + 手工 `.app` bundle，无需 Xcode）。
- 唯一待用户操作：给 `.app` 本体授予 Full Disk Access。

## Step 8 执行计划（开机自启 + 健壮性 + QA）

### 8.1 开机自启动

两条候选：

- **路径 A：`SMAppService`（推荐，macOS 13+）**
  - 在 App 里加一个「开机启动」开关，调用 `SMAppService.mainApp.register()` / `unregister()`。
  - 优点：原生 API，系统设置里统一管理，用户可随时关闭。
  - 要求：App 必须是真正的 `.app` bundle（已满足）。

- **路径 B：LaunchAgent plist（兜底）**
  - 写 `~/Library/LaunchAgents/com.user.WechatPriorityNotifier.plist`，`RunAtLoad=true`，`ProgramArguments` 指向 `.app/Contents/MacOS/WeChatPriorityNotifier`。
  - 优点：不依赖代码改动。
  - 缺点：`open` 启动的 App 与 LaunchAgent 直启的 App 进程模型略有差异；SMAppService 更干净。

先做路径 A。

### 8.2 睡眠/唤醒处理

- 监听 `NSWorkspace.didWakeNotification`。
- 唤醒后立即跑一次 `monitor.poll()`（睡眠期间可能堆积多条记录，依赖 DedupeStore 防重）。
- 睡眠前无需特殊处理（Timer 自然暂停）。

### 8.3 DB 错误指数退避

当前每 8 秒固定轮询。若连续 DB 错误（如权限被收回、DB 被锁）：

- 第 1 次错误后：间隔翻倍（8 → 16 → 32 → …，上限 5 分钟）。
- 成功一次后：恢复 8 秒。
- 防止在 DB 异常时空转刷错误日志。

### 8.4 redacted 调试导出

- 设置窗口「权限」标签加一个「导出诊断」按钮。
- 导出 JSON：macOS 版本、WeChat 版本、DB 可读状态、最近一次错误、累计统计、config 摘要（不含联系人真实姓名，用占位）。
- 便于报 bug 时附带。

### 8.5 清理日志/历史

- 设置窗口加「清空去重历史」按钮（调用 `DedupeStore.reset()`），用于排查时强制重新处理所有记录。
- 「清空最近通知列表」（重置 `recentNotifications`）。

### 8.6 手动 QA 清单

- [ ] 重启 App，确认旧通知不重放（DedupeStore checkpoint 生效）。
- [ ] 睡眠/唤醒后能恢复监控。
- [ ] 收回 Full Disk Access 后，App 显示「权限缺失」状态而非崩溃。
- [ ] WeChat 升级后（版本号变化）仍能解析字段。
- [ ] 开机自启：注销/重启后 App 自动出现在菜单栏。
- [ ] 设置窗口增删联系人，下一轮 poll 立即生效。

### 8.7 保持 App 路径稳定

- 文档强调：`.app` 必须固定在 `~/Applications/WeChatPriorityNotifier.app`，TCC 授权绑定路径。
- `build-app.sh` 已用 `rm -rf` + 重建，但路径不变，授权应保留。若 macOS 因 inode 变化要求重新授权，文档说明重新授权步骤。

## Step 8 验收标准

- App 可在系统设置里勾选「开机启动」，或通过 App 内开关注册 SMAppService。
- 连续 DB 错误后轮询间隔自动退避，恢复后回正。
- 手动 QA 清单全部通过。

## 待补的非阻塞事项（延续）

1. 采集真实群聊样本，确认 `req.subt` 形态——决定群通知副标题能否显示群内发送者。
2. ~~验证「关闭 WeChat 原生横幕后 DB 是否仍写记录」~~ **已验证（2026-07-07）：免打扰模式下 DB 仍完整写入。菜单栏 App 当前使用 `UNUserNotificationCenter`；要在免打扰下弹出，本地 ad-hoc 版本需要系统设置允许本 App 通知，并把本 App 加入专注模式白名单。Time Sensitive entitlement 属于受限 entitlement，不能作为默认本地构建方案。详见 `research/dnd-experiment.md`。**
3. `UNUserNotificationCenter` 已接入；下一步若需要点击通知直达具体微信聊天，需要补通知响应处理和可用的 deep link / AppleScript 聚焦逻辑。

## 风险

- `SMAppService` 在无签名的手工 `.app` 上可能行为不一致；若如此，回退 LaunchAgent。
- TCC 授权绑定签名 identifier；已用 `codesign --identifier com.user.WechatPriorityNotifier` 固化到 build-app.sh，重建后授权保留。
- 免打扰下是否弹出最终由 macOS Focus 策略决定；当前 App 会设置 `.timeSensitive` interruption level，但本地 ad-hoc 构建不能携带受限 Time Sensitive entitlement。日常可用路径是 Focus allow-list。
