# 真实 WeChat 通知字段校准记录

日期：2026-07-07
环境：macOS 26.5 (25F71) · WeChat 4.1.5 · com.tencent.xinWeChat

## 校准前提

Full Disk Access 已授予稳定 CLI 启动器，`probe` 显示 Notification Center DB 状态为 `readable`。

DB 路径：

```text
~/Library/Group Containers/group.com.apple.usernoted/db2/db
```

可读表：`app, categories, dbinfo, delivered, displayed, record, requests`

`record` 表列：`rec_id, app_id, uuid, data, request_date, request_last_date, delivered_date, presented, style, snooze_fire_date`

## 真实 payload 结构（关键发现）

WeChat 4.1.5 的 `record.data` 是一个 **嵌套 binary plist**，通知字段不在顶层，而在 `req` 字典下。

样例一条 WeChat 直聊记录的字段结构（值已 redacted，只保留长度/类型）：

```text
styl: num=0
app: str(len=21)            # com.tencent.xinWeChat
uuid: bytes(len=16)
resp.act: num=0
resp.for: bool=True
srce: bytes(len=16)
req.body: str(len=8)        # ← 消息正文
req.dest: num=15
req.subt: str(len=0)        # ← 直聊下为空（WeChat 不写 subt）
req.scat.id: str(len=6)     # LEGACY
req.scat.opt: num=132
req.scat.un_ha: bool=False
req.ddac: bool=False
req.atta: array             # 仅图片消息出现
req.titl: str(len=14)       # ← 聊天对方名 / 标题
req.iden: str(len=36)       # 通知唯一 id
req.usda: bytes(len=374)    # 用户数据 blob
date: num=...               # CFAbsoluteTime
orig: num=4
```

## 与默认校准映射的差异

| 字段 | 默认映射假设 | 真实位置 |
|------|------------|---------|
| directChatTitleKey | `titl` | **`req.titl`** |
| directSenderKey | `titl` | **`req.titl`** |
| groupNameKey | `titl` | **`req.titl`** |
| groupSenderKey | `subt` | **`req.subt`** |
| bodyKey | `body` | **`req.body`** |

根因：现有 `PayloadParser` 只保留顶层的 `String` 字段，把 `req`（dict 类型）整体丢弃，所以 `rawStringFields` 里只剩顶层的 `app` 等字符串。`probe latest-wechat` 因此显示全部字段为 unknown/missing。

## 直聊 vs 群聊字段形态

本次抽样（最近 27 条 WeChat 记录）中：

- 全部记录字段签名一致：`('body', 'dest', 'iden', 'titl', 'usda')`。
- 所有 `req.subt` 为空或缺失。
- 无 `req.atta` 附件（无图片消息）。

结论：在当前样本里**没有观察到群聊样本**（群聊通常会带 `subt` 表示群内发送者）。群聊字段形态仍需补充真实群聊通知后再确认。

QQ 通知（`com.tencent.qq`）的参考结构，可作为群聊形态对照（QQ 有 subt）：

```text
req.titl: str(8)
req.subt: str(非空)     # QQ 群内发送者
req.body: str(10)
req.atta: array         # 图片附件
req.iden: str(64)
```

## 群聊判断策略（待真实群聊样本验证）

候选判断逻辑：

1. 若 `req.subt` 非空 → 视为群聊，`titl`=群名，`subt`=群内发送者。
2. 若 `req.subt` 为空 → 视为直聊，`titl`=对方名兼发送者。

风险：WeChat 4.1.5 可能根本不在 Notification Center DB 里区分群聊发送者（即群聊也只写 `titl`=群名，不写 `subt`）。若如此，群聊内无法识别具体发送者，规则引擎对群聊只能做「群名 allowlist + 关键词 override」，无法做「群内特定联系人 allowlist」。

## 字段延迟观察

`record.delivered_date` 与 `req.date` 均存在，可作为延迟评估基准。本次未做实时延迟测量（需要先发一条测试消息并计时）。计划 Step 4 复测时补充。

## 推荐的新默认映射

```text
directChatTitleKey: req.titl
directSenderKey:    req.titl
groupNameKey:       req.titl
groupSenderKey:     req.subt
bodyKey:            req.body
```

要让这套映射生效，`PayloadParser` 必须改为递归展开嵌套 dict，并用点分路径（`req.titl`）作为 `rawStringFields` 的 key。

## 授权路径稳定性备注

home 目录位于外置卷 `/Volumes/NZeanData/...`。Full Disk Access 绑定的是绝对路径的二进制；重新执行 `install-cli.sh` 覆盖二进制后，macOS 可能因签名/inode 变化要求重新授权。建议安装后不再重复覆盖，或在重新授权后立即用 `probe` 复测。
