import SwiftUI
import WeChatPriorityNotifierCore

/// Settings window with a sidebar navigation layout + themed cards.
struct SettingsWindow: View {
    @ObservedObject var configStore: ConfigStore
    @ObservedObject var monitor: MonitorEngine
    @State private var selection: SidebarItem = .contacts

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
        }
        .frame(width: 620, height: 460)
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(Theme.gradient).frame(width: 28, height: 28)
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                Text("微信优先通知")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)
            .padding(.bottom, 10)

            ForEach(SidebarItem.allCases) { item in
                sidebarRow(item)
            }

            Spacer()

            statusChip
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
        }
        .frame(width: 180)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sidebarRow(_ item: SidebarItem) -> some View {
        let count = badgeCount(item)
        return Button {
            selection = item
        } label: {
            HStack(spacing: 8) {
                Image(systemName: item.icon)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(selection == item ? Theme.wechatGreen : .secondary)
                Text(item.title)
                    .font(.system(size: 13, weight: selection == item ? .semibold : .regular))
                    .foregroundStyle(selection == item ? .primary : .secondary)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill(Theme.wechatGreen.opacity(0.8)))
                }
            }
            // Whole row is the tap target: outer padding included via
            // contentShape so clicking the gaps (not just the text) switches.
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(selection == item ? Theme.wechatGreen.opacity(0.15) : .clear)
            )
        }
        .buttonStyle(.plain)
    }

    private func badgeCount(_ item: SidebarItem) -> Int {
        switch item {
        case .contacts: return configStore.config.directContacts.count
        case .groups: return configStore.config.groups.count
        case .keywords: return configStore.config.keywords.count + configStore.config.blockKeywords.count
        case .permission: return 0
        }
    }

    private var statusChip: some View {
        HStack(spacing: 5) {
            GlowDot(color: monitor.isMonitoring && monitor.dbReadable ? Theme.wechatGreen : .gray, size: 6)
            Text(monitor.dbReadable ? (monitor.isMonitoring ? "监控中" : "已暂停") : "权限缺失")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                detailHeader
                switch selection {
                case .contacts: ContactsDetail(configStore: configStore)
                case .groups: GroupsDetail(configStore: configStore)
                case .keywords: KeywordsDetail(configStore: configStore)
                case .permission: PermissionDetail(monitor: monitor)
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var detailHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(selection.title)
                    .font(.system(size: 18, weight: .bold))
                Text(selection.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: selection.icon)
                .font(.system(size: 22))
                .foregroundStyle(Theme.wechatGreen.opacity(0.5))
        }
        .padding(.bottom, 2)
    }
}

// MARK: - Sidebar items

enum SidebarItem: String, CaseIterable, Identifiable {
    case contacts, groups, keywords, permission
    var id: String { rawValue }

    var title: String {
        switch self {
        case .contacts: return "联系人"
        case .groups: return "群规则"
        case .keywords: return "关键词"
        case .permission: return "权限"
        }
    }

    var subtitle: String {
        switch self {
        case .contacts: return "管理重要联系人"
        case .groups: return "管理群通知规则"
        case .keywords: return "接收与屏蔽关键词"
        case .permission: return "磁盘访问与通知权限"
        }
    }

    var icon: String {
        switch self {
        case .contacts: return "person.crop.circle.badge.checkmark"
        case .groups: return "person.3.fill"
        case .keywords: return "text.magnifyingglass"
        case .permission: return "lock.shield"
        }
    }
}

// MARK: - Add input row

struct AddItemRow: View {
    var placeholder: String
    @Binding var text: String
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(onSubmit)
            Button {
                onSubmit()
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(text.trimmingCharacters(in: .whitespaces).isEmpty ? Color.secondary : Theme.wechatGreen)
            }
            .buttonStyle(.plain)
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

// MARK: - Contacts detail

struct ContactsDetail: View {
    @ObservedObject var configStore: ConfigStore
    @State private var newItem = ""

    private var blueGradient = LinearGradient(colors: [Theme.contactBlue, Color(hex: 0x0A8AE8)], startPoint: .top, endPoint: .bottom)

    init(configStore: ConfigStore) {
        self.configStore = configStore
    }

    var body: some View {
        GlassCard(icon: "person.crop.circle.badge.checkmark", title: "重要联系人", accent: Theme.contactBlue) {
            Text("命中以下联系人的消息将强制弹通知（填昵称片段即可，如「余泓麟」匹配「余泓麟(导师)」）")
                .font(.system(size: 11)).foregroundStyle(.secondary)

            AddItemRow(placeholder: "联系人昵称片段", text: $newItem, onSubmit: add)

            if configStore.config.directContacts.isEmpty {
                EmptyHint(text: "暂未添加联系人")
            } else {
                PillFlow(items: configStore.config.directContacts, icon: "person.fill", gradient: blueGradient) { name in
                    configStore.removeDirectContact(name)
                }
            }
        }
    }

    private func add() {
        configStore.addDirectContact(newItem)
        newItem = ""
    }
}

// MARK: - Groups detail

struct GroupsDetail: View {
    @ObservedObject var configStore: ConfigStore
    @State private var newName = ""
    @State private var newMembers = ""
    @State private var newAlwaysNotify = false

    private var indigoGradient = LinearGradient(colors: [Theme.groupIndigo, Color(hex: 0x3F5170)], startPoint: .top, endPoint: .bottom)
    private var memberGradient = LinearGradient(colors: [Theme.warnOrange, Color(hex: 0xE0860F)], startPoint: .top, endPoint: .bottom)

    init(configStore: ConfigStore) {
        self.configStore = configStore
    }

    var body: some View {
        VStack(spacing: 12) {
            GlassCard(icon: "plus.circle", title: "添加群规则", accent: Theme.groupIndigo) {
                VStack(alignment: .leading, spacing: 8) {
                    labeledField("群名", placeholder: "与微信显示名一致", text: $newName)
                    labeledField("重要成员", placeholder: "逗号分隔，如：产品负责人, 组长", text: $newMembers)
                    Toggle(isOn: $newAlwaysNotify) {
                        Text("该群所有消息都通知").font(.system(size: 11))
                    }
                    .toggleStyle(.switch).controlSize(.small)
                    Button {
                        add()
                    } label: {
                        Label("添加群规则", systemImage: "plus")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Capsule().fill(Theme.gradient))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            if configStore.config.groups.isEmpty {
                GlassCard(accent: .gray) { EmptyHint(text: "暂未添加群规则") }
            } else {
                ForEach(Array(configStore.config.groups.enumerated()), id: \.offset) { _, group in
                    groupCard(group)
                }
            }
        }
    }

    private func groupCard(_ group: GroupRule) -> some View {
        let accent = group.alwaysNotify ? Theme.wechatGreen : Theme.groupIndigo
        return GlassCard(icon: "person.3.fill", title: group.name, accent: accent) {
            VStack(alignment: .leading, spacing: 8) {
                if group.alwaysNotify {
                    Label("全部通知", systemImage: "bell.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.gradient))
                }
                if group.importantMembers.isEmpty {
                    Text("无重要成员").font(.system(size: 11)).foregroundStyle(.tertiary)
                } else {
                    Text("重要成员").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    FlowLayout(spacing: 5, lineSpacing: 5) {
                        ForEach(group.importantMembers, id: \.self) { member in
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill").font(.system(size: 7))
                                Text(member).font(.system(size: 10))
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .foregroundStyle(.white)
                            .background(Capsule().fill(memberGradient))
                        }
                    }
                }
                Button(role: .destructive) {
                    configStore.removeGroup(named: group.name)
                } label: {
                    Label("删除群规则", systemImage: "trash")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.blockRed)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func labeledField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard name.isEmpty == false else { return }
        let members = newMembers.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        configStore.addGroup(GroupRule(name: name, importantMembers: members, alwaysNotify: newAlwaysNotify))
        newName = ""; newMembers = ""; newAlwaysNotify = false
    }
}

// MARK: - Keywords detail

struct KeywordsDetail: View {
    @ObservedObject var configStore: ConfigStore
    @State private var newAllow = ""
    @State private var newBlock = ""

    private var allowGradient = LinearGradient(colors: [Theme.allowGreen, Color(hex: 0x0EAD59)], startPoint: .top, endPoint: .bottom)
    private var blockGradient = LinearGradient(colors: [Theme.blockRed, Color(hex: 0xE04848)], startPoint: .top, endPoint: .bottom)

    init(configStore: ConfigStore) {
        self.configStore = configStore
    }

    var body: some View {
        VStack(spacing: 12) {
            // Notify-all test mode
            GlassCard(icon: "hammer.fill", title: "测试模式", accent: Theme.warnOrange) {
                Toggle(isOn: Binding(
                    get: { configStore.config.notifyAll },
                    set: { configStore.setNotifyAll($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全量通知所有微信消息").font(.system(size: 12, weight: .medium))
                        Text("仅用于验证通知链路，测试后请关闭").font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            // Allow keywords
            GlassCard(icon: "checkmark.circle.fill", title: "接收关键词", accent: Theme.allowGreen) {
                Text("正文命中即弹通知，跨所有聊天（即使非重要联系人）")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                AddItemRow(placeholder: "如：紧急、asap", text: $newAllow, onSubmit: addAllow)
                if configStore.config.keywords.isEmpty {
                    EmptyHint(text: "暂无接收关键词")
                } else {
                    PillFlow(items: configStore.config.keywords, icon: "checkmark", gradient: allowGradient) { kw in
                        configStore.removeKeyword(kw)
                    }
                }
            }

            // Block keywords
            GlassCard(icon: "xmark.octagon.fill", title: "屏蔽关键词", accent: Theme.blockRed) {
                Text("正文命中即静默，优先级最高（即使重要联系人也不弹）。适合屏蔽「撤回了一条消息」「拍了拍」等噪声。")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                AddItemRow(placeholder: "如：撤回了一条消息", text: $newBlock, onSubmit: addBlock)
                if configStore.config.blockKeywords.isEmpty {
                    EmptyHint(text: "暂无屏蔽关键词")
                } else {
                    PillFlow(items: configStore.config.blockKeywords, icon: "xmark", gradient: blockGradient) { kw in
                        configStore.removeBlockKeyword(kw)
                    }
                }
            }

            // Body display
            GlassCard(icon: "eye.fill", title: "正文显示模式", accent: Theme.groupIndigo) {
                Picker("", selection: Binding(
                    get: { configStore.config.bodyDisplayMode },
                    set: { configStore.setBodyDisplayMode($0) }
                )) {
                    Label("隐藏正文", systemImage: "eye.slash").tag(BodyDisplayMode.redacted)
                    Label("显示真实正文", systemImage: "eye").tag(BodyDisplayMode.visible)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(configStore.config.bodyDisplayMode == .redacted
                     ? "通知正文显示「收到一条消息」，保护隐私"
                     : "通知正文显示真实消息内容")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    private func addAllow() { configStore.addKeyword(newAllow); newAllow = "" }
    private func addBlock() { configStore.addBlockKeyword(newBlock); newBlock = "" }
}

// MARK: - Permission detail

struct PermissionDetail: View {
    @ObservedObject var monitor: MonitorEngine

    var body: some View {
        VStack(spacing: 12) {
            GlassCard(icon: "externaldrive.fill", title: "完全磁盘访问权限", accent: monitor.dbReadable ? Theme.wechatGreen : Theme.warnOrange) {
                permissionRow(ok: monitor.dbReadable, title: "Notification Center DB", desc: "读取微信通知记录所需")
                HStack(spacing: 8) {
                    actionButton("打开完全磁盘访问") {
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
                    }
                    actionButton("重新检测", primary: false) { monitor.refreshDBStatus() }
                }
            }

            GlassCard(icon: "bell.badge.fill", title: "通知权限", accent: monitor.notificationAuthorized ? Theme.wechatGreen : Theme.warnOrange) {
                permissionRow(ok: monitor.notificationAuthorized, title: "通知授权", desc: "允许本 App 发送通知")
                permissionRow(ok: monitor.timeSensitiveNotificationsEnabled, title: "时效性通知", desc: "免打扰下穿透弹窗的关键设置")
                Text("免打扰下弹出：允许本 App 通知 → 在专注模式里把本 App 加入允许通知的 App。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    actionButton("通知设置") { openURL("x-apple.systempreferences:com.apple.preference.notifications") }
                    actionButton("专注模式") { openURL("x-apple.systempreferences:com.apple.preference.focus") }
                    actionButton("刷新", primary: false) { monitor.refreshNotificationStatus() }
                }
                Button {
                    let payload = EmittedNotification(
                        title: "测试通知", subtitle: nil,
                        body: "免打扰下能看到这条，说明系统已放行本 App",
                        sourceRecordId: "manual-test-\(Int(Date().timeIntervalSince1970))"
                    )
                    try? monitor.unEmitter.emit(payload)
                } label: {
                    Label("发送测试通知", systemImage: "paperplane.fill")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(Theme.gradient))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }

            if let error = monitor.lastError {
                GlassCard(icon: "exclamationmark.triangle.fill", title: "最近错误", accent: Theme.blockRed) {
                    Text(error).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.blockRed)
                }
            }
        }
    }

    private func permissionRow(ok: Bool, title: String, desc: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? Theme.wechatGreen : Theme.warnOrange)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 12, weight: .medium))
                Text(desc).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func actionButton(_ title: String, primary: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(primary ? Theme.wechatGreen.opacity(0.15) : Color(nsColor: .controlBackgroundColor)))
                .foregroundStyle(Theme.wechatGreen)
        }
        .buttonStyle(.plain)
    }

    private func openURL(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }
}

// MARK: - Empty hint

struct EmptyHint: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
    }
}
