# 免打扰模式对照实验记录

日期：2026-07-07
环境：macOS 26.5 (25F71) · WeChat 4.1.5 · 系统免打扰模式

## 实验目的

验证「macOS 免打扰模式下，WeChat 通知是否仍写入 Notification Center DB」。
这决定产品能否实现真正的「只让重要联系人弹窗」过滤，还是只能做二次提醒。

## 实验过程

1. 记录基准：DB 最大 rowid = 77622。
2. 开启系统免打扰模式（未单独关闭微信横幅通知）。
3. 期间正常收发消息（微信、QQ 等）。
4. 检查 DB 新增记录。

## 实验结果

免打扰期间 DB 新增 18 条记录（rowid 77623–77640），其中包括多条 `com.tencent.xinWeChat` 记录，字段完整（`req.titl` 长度 14，`req.body` 存在）。

**结论：免打扰模式下，WeChat 通知仍完整写入 Notification Center DB。**

同时实测旧 CLI/osascript 行为：免打扰期间余泓麟（allowlisted 联系人）发来新消息，程序在 09:20:13 和 09:20:38 实时检测并 `emitted` 通知（当时由 `osascript display notification` 发出）。

2026-07-07 后续修正：菜单栏 App 迁移到 `UNUserNotificationCenter` 后，通知会受 macOS 专注模式/免打扰控制。当前 App 会把命中规则的通知设置为 `.timeSensitive`，但 `com.apple.developer.usernotifications.time-sensitive` 是受限 entitlement，ad-hoc 本地签名携带它会被 AMFI 拒绝启动。默认本地构建不携带该 entitlement；免打扰下可靠路径是允许本 App 通知，并把本 App 加入当前专注模式的允许通知 App。若未来使用正式签名/授权 profile，可再启用 time-sensitive entitlement。

## 产品形态决定：分支 A（真正的优先级过滤）

| 模式 | 微信原生横幅 | App 行为 | 效果 |
|------|------------|---------|------|
| 正常模式 | 所有人都弹 | 重要联系人额外弹 1 条 | 通知冗余 |
| **免打扰模式** | **横幅被系统屏蔽** | **只有重要联系人弹（当前 App 依赖 Focus allow-list；正式签名后可增强 Time Sensitive）** | **只有重要联系人打扰用户** |

**推荐用法：保持系统免打扰开启 + 运行本 App + 把本 App 加入专注模式白名单 = 只有 allowlisted 联系人的消息会弹通知。**

## 技术机制说明

- 系统免打扰：屏蔽 App 的原生通知展示（横幅、声音、角标），但通知仍写入 Notification Center DB。
- 本 App：直接读 DB（不依赖通知展示），对命中规则的事件用 `UNUserNotificationCenter` 发射本 App 通知。
- UN 通知：属于本 App 的系统通知，会受通知权限和专注模式控制；命中规则的通知被标记为 Time Sensitive，但本地 ad-hoc 构建不能默认携带受限 entitlement，因此 Focus 白名单是日常可用路径。

## 注意事项

- 该结论基于 macOS 26.5 + WeChat 4.1.5。苹果/腾讯更新行为可能改变，需定期复测。
- 若系统没有显示或没有允许「时效性通知」，免打扰下仍会拦截本 App 通知。此时把 App 加入专注模式白名单；只有在有正式签名/授权 profile 时，才启用 time-sensitive entitlement。
- 当前实现未抑制微信原生通知（用户靠系统免打扰实现屏蔽）。若用户不想开系统免打扰，产品退化为「重要消息二次提醒」。
