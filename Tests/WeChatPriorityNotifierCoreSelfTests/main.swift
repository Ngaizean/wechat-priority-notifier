import Foundation
import SQLite3
import WeChatPriorityNotifierCore

struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    if !condition() {
        throw TestFailure(description: message)
    }
}

func testCandidatePathsPreferSequoiaGroupContainerThenLegacyDarwinPath() throws {
    let home = URL(fileURLWithPath: "/Users/tester")
    let darwin = URL(fileURLWithPath: "/var/folders/example/0", isDirectory: true)

    let candidates = NotificationDatabaseLocator.candidatePaths(
        homeDirectory: home,
        darwinUserDirectory: darwin
    )

    try expect(
        candidates.map(\.path) == [
            "/Users/tester/Library/Group Containers/group.com.apple.usernoted/db2/db",
            "/var/folders/example/0/com.apple.notificationcenter/db2/db"
        ],
        "database candidate path order did not match"
    )
}

func testCandidatePathsRemoveDuplicates() throws {
    let home = URL(fileURLWithPath: "/Users/tester")
    let sequoiaPath = URL(
        fileURLWithPath: "/Users/tester/Library/Group Containers/group.com.apple.usernoted/db2/db"
    )

    let candidates = NotificationDatabaseLocator.candidatePaths(
        homeDirectory: home,
        darwinUserDirectory: sequoiaPath.deletingLastPathComponent().deletingLastPathComponent()
    )

    try expect(
        Set(candidates.map(\.path)).count == candidates.count,
        "database candidate paths should not contain duplicates"
    )
}

func testParsesBundleIdentifierAndVersionFromInfoPlistData() throws {
    let plist: [String: Any] = [
        "CFBundleIdentifier": "com.tencent.xinWeChat",
        "CFBundleShortVersionString": "4.1.5"
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .xml,
        options: 0
    )

    let metadata = try WeChatInfoPlistParser.parse(data)

    try expect(
        metadata.bundleIdentifier == "com.tencent.xinWeChat",
        "bundle identifier did not parse"
    )
    try expect(metadata.version == "4.1.5", "bundle version did not parse")
}

func testTreatsMissingVersionAsNil() throws {
    let plist: [String: Any] = [
        "CFBundleIdentifier": "com.tencent.xinWeChat"
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .binary,
        options: 0
    )

    let metadata = try WeChatInfoPlistParser.parse(data)

    try expect(
        metadata.bundleIdentifier == "com.tencent.xinWeChat",
        "bundle identifier did not parse when version is missing"
    )
    try expect(metadata.version == nil, "missing version should parse as nil")
}

func testSchemaInspectorReadsFixtureTablesAndColumns() throws {
    let dbURL = try makeSQLiteFixture(statements: [
        "CREATE TABLE app (identifier TEXT NOT NULL, display_name TEXT)",
        "CREATE TABLE record (id INTEGER PRIMARY KEY, data BLOB, delivered_date REAL)"
    ])

    let schema = try SQLiteSchemaInspector.inspectDatabase(at: dbURL)
    let tableNames = schema.tables.map(\.name)

    try expect(tableNames == ["app", "record"], "schema should contain app and record tables")

    guard let recordTable = schema.tables.first(where: { $0.name == "record" }) else {
        throw TestFailure(description: "record table missing")
    }

    try expect(
        recordTable.columns.map(\.name) == ["id", "data", "delivered_date"],
        "record columns did not match fixture schema"
    )
    try expect(
        recordTable.columns.first?.primaryKeyPosition == 1,
        "record id should be reported as primary key"
    )
}

func testSchemaInspectorReportsMissingDatabase() throws {
    let missingURL = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("wechat-priority-notifier-missing-\(UUID().uuidString).sqlite")

    do {
        _ = try SQLiteSchemaInspector.inspectDatabase(at: missingURL)
        throw TestFailure(description: "missing database should throw")
    } catch let error as SQLiteInspectionError {
        switch error {
        case .databaseNotFound(let path):
            try expect(path == missingURL.path, "missing database error should include path")
        default:
            throw TestFailure(description: "unexpected missing database error: \(error)")
        }
    }
}

func makeSQLiteFixture(statements: [String]) throws -> URL {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let dbURL = directory.appendingPathComponent("fixture.sqlite")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else {
        throw TestFailure(description: "failed to create SQLite fixture")
    }

    defer {
        sqlite3_close(db)
    }

    for statement in statements {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(db, statement, nil, nil, &errorMessage)
        if result != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "unknown SQLite error"
            sqlite3_free(errorMessage)
            throw TestFailure(description: "failed fixture SQL: \(message)")
        }
    }

    return dbURL
}

func testPayloadParserParsesXMLFixture() throws {
    let data = try makePayloadFixture(format: .xml)

    let payload = try PayloadParser.parse(data)

    try expect(payload.app == "com.tencent.xinWeChat", "payload app did not parse")
    try expect(payload.title == "导师", "payload title did not parse")
    try expect(payload.subtitle == "课题组", "payload subtitle did not parse")
    try expect(payload.body == "明天上午讨论实验结果", "payload body did not parse")
    try expect(payload.rawStringFields["titl"] == "导师", "raw title did not parse")
}

func testPayloadParserParsesBinaryFixture() throws {
    let data = try makePayloadFixture(format: .binary)

    let payload = try PayloadParser.parse(data)

    try expect(payload.app == "com.tencent.xinWeChat", "binary payload app did not parse")
    try expect(payload.title == "导师", "binary payload title did not parse")
    try expect(payload.subtitle == "课题组", "binary payload subtitle did not parse")
    try expect(payload.body == "明天上午讨论实验结果", "binary payload body did not parse")
}

func testPayloadParserToleratesMissingOptionalKeys() throws {
    let plist: [String: Any] = [
        "app": "com.tencent.xinWeChat",
        "titl": "导师"
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .binary,
        options: 0
    )

    let payload = try PayloadParser.parse(data)

    try expect(payload.app == "com.tencent.xinWeChat", "payload app did not parse")
    try expect(payload.title == "导师", "payload title did not parse")
    try expect(payload.subtitle == nil, "missing subtitle should be nil")
    try expect(payload.body == nil, "missing body should be nil")
}

func testPayloadParserRejectsInvalidData() throws {
    do {
        _ = try PayloadParser.parse(Data("not a plist".utf8))
        throw TestFailure(description: "invalid payload should throw")
    } catch let error as PayloadParserError {
        switch error {
        case .invalidPlist:
            return
        }
    }
}

func testPayloadParserFlattensNestedDictFields() throws {
    // Mirrors the real WeChat 4.1.5 payload shape: notification fields live
    // under a nested `req` dictionary, not at the top level.
    let plist: [String: Any] = [
        "app": "com.tencent.xinWeChat",
        "req": [
            "titl": "导师",
            "body": "明天上午讨论实验结果",
            "subt": "",
            "iden": "REQ-IDENTIFIER",
            "scat": [
                "id": "LEGACY"
            ] as [String: Any]
        ] as [String: Any]
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .binary,
        options: 0
    )

    let payload = try PayloadParser.parse(data)

    try expect(payload.app == "com.tencent.xinWeChat", "nested payload top app did not parse")
    try expect(
        payload.rawStringFields["req.titl"] == "导师",
        "nested req.titl should be addressable via dotted path"
    )
    try expect(
        payload.rawStringFields["req.body"] == "明天上午讨论实验结果",
        "nested req.body should be addressable via dotted path"
    )
    try expect(
        payload.rawStringFields["req.scat.id"] == "LEGACY",
        "deeply nested req.scat.id should be addressable"
    )
    try expect(
        payload.rawStringFields["titl"] == nil,
        "flat titl key should not exist for nested-only payload"
    )
}

func makePayloadFixture(format: PropertyListSerialization.PropertyListFormat) throws -> Data {
    let plist: [String: Any] = [
        "app": "com.tencent.xinWeChat",
        "titl": "导师",
        "subt": "课题组",
        "body": "明天上午讨论实验结果",
        "ignoredNumber": 7
    ]
    return try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: format,
        options: 0
    )
}

func testDirectChatFixtureExtractsNormalizedWeChatEvent() throws {
    let payload = try PayloadParser.parse(
        makePayloadFixture(
            format: .binary,
            fields: [
                "app": "com.tencent.xinWeChat",
                "titl": "导师",
                "body": "明天上午讨论实验结果"
            ]
        )
    )
    let record = RawNotificationRecord(
        sourceRecordId: "record-1",
        deliveredAt: Date(timeIntervalSince1970: 100),
        bundleIdentifier: nil,
        payload: payload
    )
    // Flat (legacy) mapping exercises the extractor independently of the
    // nested default mapping, which is covered by the nested payload tests.
    let flatMapping = WeChatCalibrationMapping(
        directChatTitleKey: "titl",
        directSenderKey: "titl",
        groupNameKey: "titl",
        groupSenderKey: "subt",
        bodyKey: "body"
    )

    let event = try expectEvent(WeChatEventExtractor.extract(record, mapping: flatMapping))

    try expect(event.sourceRecordId == "record-1", "event id did not match")
    try expect(event.chatTitle == "导师", "direct chat title should come from titl")
    try expect(event.sender == "导师", "direct sender should come from titl")
    try expect(event.groupName == nil, "direct chat should not have group name")
    try expect(event.bodyPreview == "明天上午讨论实验结果", "body preview did not match")
}

func testGroupChatFixtureExtractsNormalizedWeChatEvent() throws {
    let data = try makePayloadFixture(
        format: .binary,
        fields: [
            "app": "com.tencent.xinWeChat",
            "titl": "课题组",
            "subt": "导师",
            "body": "请大家更新进展"
        ]
    )
    let payload = try PayloadParser.parse(data)
    let record = RawNotificationRecord(
        sourceRecordId: "record-2",
        deliveredAt: Date(timeIntervalSince1970: 200),
        bundleIdentifier: "com.tencent.xinWeChat",
        payload: payload
    )
    let flatMapping = WeChatCalibrationMapping(
        directChatTitleKey: "titl",
        directSenderKey: "titl",
        groupNameKey: "titl",
        groupSenderKey: "subt",
        bodyKey: "body"
    )

    let event = try expectEvent(WeChatEventExtractor.extract(record, mapping: flatMapping))

    try expect(event.chatTitle == "课题组", "group chat title should come from titl")
    try expect(event.sender == "导师", "group sender should come from subt")
    try expect(event.groupName == "课题组", "group name should come from titl")
    try expect(event.bodyPreview == "请大家更新进展", "group body did not match")
}

func testNestedWeChatPayloadExtractsRealFields() throws {
    // Mirrors the real WeChat 4.1.5 payload shape with the default mapping,
    // which now points at the nested `req.*` fields.
    let plist: [String: Any] = [
        "app": "com.tencent.xinWeChat",
        "req": [
            "titl": "导师",
            "body": "明天上午讨论实验结果",
            "iden": "REQ-IDENTIFIER"
        ] as [String: Any]
    ]
    let data = try PropertyListSerialization.data(
        fromPropertyList: plist,
        format: .binary,
        options: 0
    )
    let payload = try PayloadParser.parse(data)
    let record = RawNotificationRecord(
        sourceRecordId: "record-nested",
        deliveredAt: Date(timeIntervalSince1970: 300),
        bundleIdentifier: "com.tencent.xinWeChat",
        payload: payload
    )

    let event = try expectEvent(WeChatEventExtractor.extract(record))

    try expect(event.chatTitle == "导师", "nested direct chat title should come from req.titl")
    try expect(event.sender == "导师", "nested direct sender should come from req.titl")
    try expect(event.groupName == nil, "nested direct chat should not have group name")
    try expect(event.bodyPreview == "明天上午讨论实验结果", "nested body should come from req.body")
}

func testConfiguredCalibrationMappingExtractsCustomFields() throws {
    let data = try makePayloadFixture(
        format: .binary,
        fields: [
            "app": "com.tencent.xinWeChat",
            "chat": "项目群",
            "from": "产品负责人",
            "text": "晚上前确认版本"
        ]
    )
    let payload = try PayloadParser.parse(data)
    let record = RawNotificationRecord(
        sourceRecordId: "record-3",
        deliveredAt: nil,
        bundleIdentifier: nil,
        payload: payload
    )
    let mapping = WeChatCalibrationMapping(
        directChatTitleKey: "chat",
        directSenderKey: "from",
        groupNameKey: "chat",
        groupSenderKey: "from",
        bodyKey: "text"
    )

    let event = try expectEvent(WeChatEventExtractor.extract(record, mapping: mapping))

    try expect(event.chatTitle == "项目群", "custom chat title did not match")
    try expect(event.sender == "产品负责人", "custom sender did not match")
    try expect(event.groupName == "项目群", "custom group name did not match")
    try expect(event.bodyPreview == "晚上前确认版本", "custom body did not match")
}

func testCalibrationStoreSavesAndLoadsMapping() throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-calibration-\(UUID().uuidString)", isDirectory: true)
    let store = CalibrationStore(directory: directory)
    let mapping = WeChatCalibrationMapping(
        directChatTitleKey: "chat",
        directSenderKey: "sender",
        groupNameKey: "group",
        groupSenderKey: "member",
        bodyKey: "message"
    )

    try store.save(mapping)
    let loaded = try store.load()

    try expect(loaded == mapping, "loaded calibration mapping should match saved mapping")
}

func testCalibrationStoreDefaultDirectoryHonorsEnvironmentOverride() throws {
    let directory = CalibrationStore.defaultDirectory(
        environment: ["WECHAT_PRIORITY_NOTIFIER_CONFIG_DIR": "/tmp/custom-config"],
        homeDirectory: URL(fileURLWithPath: "/Users/tester", isDirectory: true)
    )

    try expect(directory.path == "/tmp/custom-config", "config override directory did not apply")
}

func testNotificationRecordReaderReadsLatestPayloadFixture() throws {
    let payloadData = try makePayloadFixture(
        format: .binary,
        fields: [
            "app": "com.tencent.xinWeChat",
            "titl": "导师",
            "body": "准备开会"
        ]
    )
    let dbURL = try makeNotificationRecordFixture(payloadData: payloadData)

    let records = try NotificationRecordReader.fetchLatestRecords(from: dbURL, limit: 5)

    try expect(records.count == 1, "record reader should return one fixture record")
    try expect(records[0].sourceRecordId == "1", "fixture rowid should be 1")
    try expect(records[0].payload.app == "com.tencent.xinWeChat", "record payload app did not parse")
    try expect(records[0].payload.title == "导师", "record payload title did not parse")
}

func testFullDiskAccessGuideUsesStableUserApplicationsPath() throws {
    let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
    let stablePath = FullDiskAccessGuide.defaultStableInstallPath(homeDirectory: home)

    try expect(
        stablePath == "/Users/tester/Applications/WeChatPriorityNotifier/wechat-priority-notifier",
        "stable install path should be under user Applications"
    )
}

func testFullDiskAccessGuideFormatterIncludesVerificationCommand() throws {
    let guide = FullDiskAccessGuide(
        currentExecutablePath: "/tmp/debug/wechat-priority-notifier",
        stableInstallPath: "/Users/tester/Applications/WeChatPriorityNotifier/wechat-priority-notifier"
    )

    let formatted = FullDiskAccessGuideFormatter.format(guide)

    try expect(
        formatted.contains("Full Disk Access Setup"),
        "guide should include heading"
    )
    try expect(
        formatted.contains("/Users/tester/Applications/WeChatPriorityNotifier/wechat-priority-notifier probe latest-wechat --redacted"),
        "guide should include rerun command"
    )
    try expect(
        formatted.contains("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"),
        "guide should include System Settings URL"
    )
}

func testCalibrationArgumentParserBuildsMappingFromFlags() throws {
    let mapping = try CalibrationArgumentParser.parseMapping([
        "--direct-chat-title", "titl",
        "--direct-sender", "from",
        "--group-name", "group",
        "--group-sender", "member",
        "--body", "body"
    ])

    try expect(mapping.directChatTitleKey == "titl", "direct chat title key mismatch")
    try expect(mapping.directSenderKey == "from", "direct sender key mismatch")
    try expect(mapping.groupNameKey == "group", "group name key mismatch")
    try expect(mapping.groupSenderKey == "member", "group sender key mismatch")
    try expect(mapping.bodyKey == "body", "body key mismatch")
}

func testCalibrationArgumentParserRejectsMissingValue() throws {
    do {
        _ = try CalibrationArgumentParser.parseMapping(["--body"])
        throw TestFailure(description: "missing value should throw")
    } catch let error as CalibrationArgumentError {
        switch error {
        case .missingValue(let flag):
            try expect(flag == "--body", "missing value should identify flag")
        default:
            throw TestFailure(description: "unexpected calibration argument error: \(error)")
        }
    }
}

func testEventSummaryFormatterRedactsRawFieldValues() throws {
    let event = WeChatNotificationEvent(
        sourceRecordId: "record-1",
        deliveredAt: nil,
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "明天上午讨论实验结果",
        rawFieldSummary: [
            "titl": "导师",
            "body": "明天上午讨论实验结果"
        ]
    )

    let formatted = EventSummaryFormatter.format(event, redacted: true)

    try expect(formatted.contains("titl=[redacted"), "raw title should be redacted")
    try expect(formatted.contains("body=[redacted"), "raw body should be redacted")
    try expect(!formatted.contains("明天上午讨论实验结果"), "body text should not appear")
}

func expectEvent(_ event: WeChatNotificationEvent?) throws -> WeChatNotificationEvent {
    guard let event else {
        throw TestFailure(description: "expected WeChat event")
    }
    return event
}

func makeNotificationRecordFixture(payloadData: Data) throws -> URL {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-record-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let dbURL = directory.appendingPathComponent("notification.sqlite")
    var db: OpaquePointer?
    guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let db else {
        throw TestFailure(description: "failed to create notification fixture")
    }
    defer {
        sqlite3_close(db)
    }

    var errorMessage: UnsafeMutablePointer<CChar>?
    guard sqlite3_exec(db, "CREATE TABLE record (data BLOB, delivered_date REAL)", nil, nil, &errorMessage) == SQLITE_OK else {
        let message = errorMessage.map { String(cString: $0) } ?? "unknown SQLite error"
        sqlite3_free(errorMessage)
        throw TestFailure(description: "failed to create record table: \(message)")
    }

    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, "INSERT INTO record (data, delivered_date) VALUES (?, ?)", -1, &statement, nil) == SQLITE_OK else {
        throw TestFailure(description: "failed to prepare record insert")
    }
    defer {
        sqlite3_finalize(statement)
    }

    payloadData.withUnsafeBytes { rawBuffer in
        _ = sqlite3_bind_blob(
            statement,
            1,
            rawBuffer.baseAddress,
            Int32(payloadData.count),
            unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        )
    }
    sqlite3_bind_double(statement, 2, 100)

    guard sqlite3_step(statement) == SQLITE_DONE else {
        throw TestFailure(description: "failed to insert record fixture")
    }

    return dbURL
}

func makePayloadFixture(
    format: PropertyListSerialization.PropertyListFormat,
    fields: [String: Any]
) throws -> Data {
    try PropertyListSerialization.data(
        fromPropertyList: fields,
        format: format,
        options: 0
    )
}

// MARK: - Rule engine helpers

func makeEvent(
    sourceRecordId: String,
    chatTitle: String?,
    sender: String?,
    groupName: String?,
    bodyPreview: String?,
    reqIden: String? = nil
) -> WeChatNotificationEvent {
    var raw: [String: String] = [:]
    if let reqIden { raw["req.iden"] = reqIden }
    return WeChatNotificationEvent(
        sourceRecordId: sourceRecordId,
        deliveredAt: nil,
        chatTitle: chatTitle,
        sender: sender,
        groupName: groupName,
        bodyPreview: bodyPreview,
        rawFieldSummary: raw
    )
}

// MARK: - Rule engine tests

func testRuleEngineNotifiesAllowlistedDirectContact() throws {
    let config = RuleConfig(directContacts: ["导师"])
    let event = makeEvent(
        sourceRecordId: "r1",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "在吗"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "allowlisted direct contact should notify")
    try expect(decision.reason == .directContactAllowlisted, "reason should be direct contact allowlisted")
}

func testRuleEngineSuppressesUnknownDirectContact() throws {
    let config = RuleConfig(directContacts: ["导师"])
    let event = makeEvent(
        sourceRecordId: "r2",
        chatTitle: "陌生联系人",
        sender: "陌生联系人",
        groupName: nil,
        bodyPreview: "你好"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "unknown direct contact should be suppressed")
    try expect(decision.reason == .notAllowlisted, "reason should be not allowlisted")
}

func testRuleEngineNotifiesGroupImportantMember() throws {
    let config = RuleConfig(
        groups: [GroupRule(name: "项目群", importantMembers: ["产品负责人"], alwaysNotify: false)]
    )
    let event = makeEvent(
        sourceRecordId: "r3",
        chatTitle: "项目群",
        sender: "产品负责人",
        groupName: "项目群",
        bodyPreview: "确认版本"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "important group member should notify")
    try expect(decision.reason == .groupImportantMember, "reason should be group important member")
}

func testRuleEngineSuppressesGroupNonImportantMember() throws {
    let config = RuleConfig(
        groups: [GroupRule(name: "项目群", importantMembers: ["产品负责人"], alwaysNotify: false)]
    )
    let event = makeEvent(
        sourceRecordId: "r4",
        chatTitle: "项目群",
        sender: "普通成员",
        groupName: "项目群",
        bodyPreview: "随便聊聊"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "non-important group member should be suppressed")
}

func testRuleEngineKeywordOverrideNotifiesAcrossChatTypes() throws {
    let config = RuleConfig(directContacts: [], keywords: ["紧急"])
    let event = makeEvent(
        sourceRecordId: "r5",
        chatTitle: "陌生群",
        sender: "陌生人",
        groupName: "陌生群",
        bodyPreview: "紧急情况求助"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "keyword override should notify even in unlisted group")
    try expect(decision.reason == .keywordOverride, "reason should be keyword override")
}

func testRuleEngineGroupAlwaysNotifyOverridesMemberCheck() throws {
    let config = RuleConfig(
        groups: [GroupRule(name: "全员群", importantMembers: [], alwaysNotify: true)]
    )
    let event = makeEvent(
        sourceRecordId: "r6",
        chatTitle: "全员群",
        sender: "任意成员",
        groupName: "全员群",
        bodyPreview: "日常消息"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "always-notify group should notify any member")
    try expect(decision.reason == .groupAlwaysNotify, "reason should be group always-notify")
}

func testRuleEngineDirectContactMatchesBySubstring() throws {
    // Substring match: "余泓麟" should hit a contact shown as "余泓麟(导师)".
    let config = RuleConfig(directContacts: ["余泓麟"])
    let event = makeEvent(
        sourceRecordId: "r-sub-1",
        chatTitle: "余泓麟(导师)",
        sender: "余泓麟(导师)",
        groupName: nil,
        bodyPreview: "在吗"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "partial contact name should match via substring")
    try expect(decision.reason == .directContactAllowlisted, "reason should be direct contact allowlisted")
}

func testRuleEngineGroupImportantMemberMatchesBySubstring() throws {
    // Substring match for a group member too.
    let config = RuleConfig(
        groups: [GroupRule(name: "项目群", importantMembers: ["产品"], alwaysNotify: false)]
    )
    let event = makeEvent(
        sourceRecordId: "r-sub-2",
        chatTitle: "项目群",
        sender: "产品负责人",
        groupName: "项目群",
        bodyPreview: "确认版本"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "partial member name should match via substring")
    try expect(decision.reason == .groupImportantMember, "reason should be group important member")
}

func testRuleEngineSubstringMatchIsCaseInsensitive() throws {
    let config = RuleConfig(directContacts: ["john"])
    let event = makeEvent(
        sourceRecordId: "r-sub-3",
        chatTitle: "John Doe",
        sender: "John Doe",
        groupName: nil,
        bodyPreview: "hi"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "substring match should be case-insensitive")
}

func testRuleEngineNotifyAllOverridesAllowlistRules() throws {
    let config = RuleConfig(notifyAll: true)
    let event = makeEvent(
        sourceRecordId: "r-notify-all",
        chatTitle: "陌生联系人",
        sender: "陌生联系人",
        groupName: nil,
        bodyPreview: nil
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .notify, "notify-all mode should notify any parsed event")
    try expect(decision.reason == .notifyAll, "reason should identify notify-all mode")
}

func testRuleEngineBlockKeywordSuppressesAllowlistedContact() throws {
    // Block keyword beats an allowlisted direct contact.
    let config = RuleConfig(directContacts: ["导师"], blockKeywords: ["撤回了一条消息"])
    let event = makeEvent(
        sourceRecordId: "r-block-1",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "导师 撤回了一条消息"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "block keyword should suppress even allowlisted contact")
    try expect(decision.reason == .blockKeywordOverride, "reason should identify block keyword")
}

func testRuleEngineBlockKeywordBeatsAllowKeyword() throws {
    // Block keyword beats allow keyword when both match the same body.
    let config = RuleConfig(keywords: ["紧急"], blockKeywords: ["撤回"])
    let event = makeEvent(
        sourceRecordId: "r-block-2",
        chatTitle: "陌生群",
        sender: "陌生人",
        groupName: "陌生群",
        bodyPreview: "紧急：撤回了一条消息"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "block keyword should beat allow keyword")
    try expect(decision.reason == .blockKeywordOverride, "reason should identify block keyword priority")
}

func testRuleEngineBlockKeywordBeatsNotifyAll() throws {
    // Block keyword even beats notifyAll test mode (noise stays suppressed).
    let config = RuleConfig(notifyAll: true, blockKeywords: ["拍了拍"])
    let event = makeEvent(
        sourceRecordId: "r-block-3",
        chatTitle: "任意联系人",
        sender: "任意联系人",
        groupName: nil,
        bodyPreview: "某人 拍了拍 我"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "block keyword should beat notifyAll")
    try expect(decision.reason == .blockKeywordOverride, "reason should identify block keyword")
}

func testRuleEngineBlockKeywordCaseInsensitive() throws {
    let config = RuleConfig(notifyAll: true, blockKeywords: ["RECALLED"])
    let event = makeEvent(
        sourceRecordId: "r-block-4",
        chatTitle: "x",
        sender: "x",
        groupName: nil,
        bodyPreview: "message recalled"
    )

    let decision = RuleEngine.decide(event: event, config: config)

    try expect(decision.action == .suppress, "block keyword should match case-insensitively")
}

func testRuleConfigDecodesMissingBlockKeywordsAsEmpty() throws {
    let data = Data("""
    {
      "version": 1,
      "directContacts": ["导师"],
      "keywords": ["紧急"]
    }
    """.utf8)

    let config = try JSONDecoder().decode(RuleConfig.self, from: data)

    try expect(config.blockKeywords == [], "missing blockKeywords should default to empty")
}

func testRuleConfigStoreRoundTripsBlockKeywords() throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wxpn-blockkw-\(UUID().uuidString)", isDirectory: true)
    let store = RuleConfigStore(directory: directory)
    let config = RuleConfig(keywords: ["紧急"], blockKeywords: ["撤回了一条消息", "拍了拍"])

    try store.save(config)
    let loaded = try store.load()

    try expect(loaded.blockKeywords == ["撤回了一条消息", "拍了拍"], "block keywords should round-trip")
}

func testRuleArgumentParserParsesBlockKeyword() throws {
    let config = try RuleArgumentParser.parseConfig([
        "--keyword", "紧急",
        "--block-keyword", "撤回了一条消息",
        "--block-keyword", "拍了拍"
    ])

    try expect(config.keywords == ["紧急"], "allow keyword should parse")
    try expect(config.blockKeywords == ["撤回了一条消息", "拍了拍"], "block keywords should parse in order")
}

func testRuleConfigStoreSavesAndLoadsConfig() throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-rules-\(UUID().uuidString)", isDirectory: true)
    let store = RuleConfigStore(directory: directory)
    let config = RuleConfig(
        directContacts: ["导师"],
        groups: [GroupRule(name: "项目群", importantMembers: ["产品负责人"], alwaysNotify: true)],
        keywords: ["紧急"],
        bodyDisplayMode: .visible
    )

    try store.save(config)
    let loaded = try store.load()

    try expect(loaded == config, "loaded rule config should match saved config")
}

func testRuleConfigStoreReturnsEmptyWhenNoFile() throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-rules-empty-\(UUID().uuidString)", isDirectory: true)
    let store = RuleConfigStore(directory: directory)

    let loaded = try store.load()

    try expect(loaded == .empty, "missing rules file should yield empty config")
    try expect(loaded.directContacts.isEmpty, "empty config should have no direct contacts")
}

func testRuleConfigDecodesMissingNotifyAllAsFalse() throws {
    let data = Data("""
    {
      "version": 1,
      "directContacts": ["导师"],
      "groups": [],
      "keywords": ["紧急"],
      "bodyDisplayMode": "redacted"
    }
    """.utf8)

    let config = try JSONDecoder().decode(RuleConfig.self, from: data)

    try expect(config.notifyAll == false, "missing notifyAll should default to false")
    try expect(config.directContacts == ["导师"], "old config direct contacts should decode")
}

func testDedupeStoreRecordsAndDetectsSeenIds() throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wechat-priority-notifier-dedupe-\(UUID().uuidString)", isDirectory: true)
    let store = DedupeStore(directory: directory)

    let firstSeen = try store.seen("id-1")
    let secondSeen = try store.seen("id-1")
    let newSeen = try store.seen("id-2")

    try expect(firstSeen == true, "first occurrence should be reported as new")
    try expect(secondSeen == false, "duplicate id should be reported as already seen")
    try expect(newSeen == true, "different id should be reported as new")
}

func testDedupeStorePrefersReqIdenAsKey() throws {
    let event = makeEvent(
        sourceRecordId: "record-99",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "内容",
        reqIden: "REQ-UNIQUE-ID"
    )

    try expect(
        DedupeStore.dedupeKey(for: event) == "REQ-UNIQUE-ID",
        "dedupe key should prefer req.iden over record id"
    )

    let eventWithoutIden = makeEvent(
        sourceRecordId: "record-100",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "内容"
    )
    try expect(
        DedupeStore.dedupeKey(for: eventWithoutIden) == "record-100",
        "dedupe key should fall back to record id when req.iden is absent"
    )
}

func testRuleArgumentParserBuildsConfigFromFlags() throws {
    let config = try RuleArgumentParser.parseConfig([
        "--direct-contact", "导师",
        "--direct-contact", "产品负责人",
        "--group", "项目群:产品负责人,组长",
        "--keyword", "紧急",
        "--body-mode", "visible"
    ])

    try expect(config.directContacts == ["导师", "产品负责人"], "direct contacts should parse in order")
    try expect(config.groups.count == 1, "one group rule should parse")
    try expect(config.groups[0].name == "项目群", "group name should parse")
    try expect(config.groups[0].importantMembers == ["产品负责人", "组长"], "group members should parse")
    try expect(config.groups[0].alwaysNotify == false, "group should default to important-only")
    try expect(config.keywords == ["紧急"], "keyword should parse")
    try expect(config.bodyDisplayMode == .visible, "body mode should parse")
}

func testRuleArgumentParserParsesAlwaysNotifyGroup() throws {
    let config = try RuleArgumentParser.parseConfig([
        "--group", "公告群::always"
    ])

    try expect(config.groups.count == 1, "one group rule should parse")
    try expect(config.groups[0].name == "公告群", "group name should parse")
    try expect(config.groups[0].importantMembers == [], "always-notify group can have empty members")
    try expect(config.groups[0].alwaysNotify == true, "group should be marked always-notify")
}

func testRuleArgumentParserParsesNotifyAll() throws {
    let config = try RuleArgumentParser.parseConfig([
        "--notify-all",
        "--keyword", "紧急"
    ])

    try expect(config.notifyAll == true, "notify-all flag should enable test mode")
    try expect(config.keywords == ["紧急"], "notify-all should not discard other flags")
}

func testRuleArgumentParserRejectsUnknownFlag() throws {
    do {
        _ = try RuleArgumentParser.parseConfig(["--bogus", "value"])
        throw TestFailure(description: "unknown flag should throw")
    } catch let error as RuleArgumentError {
        switch error {
        case .unknownFlag:
            return
        default:
            throw TestFailure(description: "unexpected rule argument error: \(error)")
        }
    }
}

// MARK: - AppleScript notifier script generation

func testAppleScriptNotifierScriptIncludesBodyNotJustTitle() throws {
    // Regression: the first `display notification` argument is the BODY.
    // An earlier bug passed title as both args, silently dropping the body.
    let payload = EmittedNotification(
        title: "导师",
        subtitle: "课题组",
        body: "明天讨论",
        sourceRecordId: "r-as-1"
    )
    let script = AppleScriptNotifier.script(for: payload)

    try expect(script.contains("\"明天讨论\""), "script body argument should carry the message body")
    try expect(script.contains("with title \"导师\""), "script should set the title")
    try expect(script.contains("subtitle \"课题组\""), "script should include subtitle when present")
    try expect(!script.contains("with title \"明天讨论\""), "body must not be reused as the title")
}

func testAppleScriptNotifierScriptEscapesQuotesAndControlChars() throws {
    let payload = EmittedNotification(
        title: "a\"b",
        subtitle: nil,
        body: "line1\nline2\ttab",
        sourceRecordId: "r-as-2"
    )
    let script = AppleScriptNotifier.script(for: payload)

    // Double-quotes are backslash-escaped; control chars folded to spaces so
    // the literal stays on one line and osascript can parse it.
    try expect(script.contains("\"a\\\"b\""), "embedded double-quote should be escaped")
    try expect(!script.contains("\n"), "newline in body must not break the one-line script")
}

// MARK: - Notification formatter + coordinator tests

func testFormatterDirectChatRedactedBody() throws {
    let event = makeEvent(
        sourceRecordId: "r1",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "明天开会"
    )
    let config = RuleConfig(directContacts: ["导师"], bodyDisplayMode: .redacted)
    let decision = RuleEngine.decide(event: event, config: config)

    let formatted = NotificationFormatter.format(event: event, decision: decision, config: config)

    try expect(formatted.title == "导师", "direct chat title should be contact name")
    try expect(formatted.subtitle == nil, "direct chat should have no subtitle")
    try expect(formatted.body == "收到一条消息", "redacted body should be placeholder")
}

func testFormatterGroupChatWithSenderSubtitle() throws {
    let event = makeEvent(
        sourceRecordId: "r2",
        chatTitle: "项目群",
        sender: "产品负责人",
        groupName: "项目群",
        bodyPreview: "确认版本"
    )
    let config = RuleConfig(
        groups: [GroupRule(name: "项目群", importantMembers: ["产品负责人"])],
        bodyDisplayMode: .visible
    )
    let decision = RuleEngine.decide(event: event, config: config)

    let formatted = NotificationFormatter.format(event: event, decision: decision, config: config)

    try expect(formatted.title == "项目群", "group chat title should be group name")
    try expect(formatted.subtitle == "产品负责人", "group chat subtitle should be in-group sender")
    try expect(formatted.body == "确认版本", "visible body should show real text")
}

func testCoordinatorEmitsOnlyForNotifyAndNewEvents() throws {
    let dedupeDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wxpn-coord-emit-\(UUID().uuidString)", isDirectory: true)
    let coordinator = NotificationCoordinator(
        dedupeStore: DedupeStore(directory: dedupeDir),
        emitter: CapturingNotifier()
    )

    let config = RuleConfig(directContacts: ["导师"])
    let events = [
        makeEvent(sourceRecordId: "r1", chatTitle: "导师", sender: "导师", groupName: nil, bodyPreview: "在吗"),
        makeEvent(sourceRecordId: "r2", chatTitle: "陌生人", sender: "陌生人", groupName: nil, bodyPreview: "你好")
    ]

    let result = try coordinator.process(events: events, config: config)

    try expect(result.summary.evaluated == 2, "should evaluate both events")
    try expect(result.summary.notified == 1, "should notify only allowlisted contact")
    try expect(result.summary.suppressed == 1, "should suppress unknown contact")
    let emitted = (coordinator.emitter as? CapturingNotifier)?.captured ?? []
    try expect(emitted.count == 1, "should emit exactly one notification")
    try expect(emitted.first?.sourceRecordId == "r1", "emitted notification should carry allowlisted record id")
}

func testCoordinatorDedupesRepeatedNotifyEvent() throws {
    let dedupeDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wxpn-coord-dedupe-\(UUID().uuidString)", isDirectory: true)
    let capturing = CapturingNotifier()
    let coordinator = NotificationCoordinator(
        dedupeStore: DedupeStore(directory: dedupeDir),
        emitter: capturing
    )

    let config = RuleConfig(directContacts: ["导师"])
    // Same req.iden across two runs => second run should dedupe.
    let event = makeEvent(
        sourceRecordId: "r1",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "在吗",
        reqIden: "REQ-UNIQUE"
    )

    let first = try coordinator.process(events: [event], config: config)
    let second = try coordinator.process(events: [event], config: config)

    try expect(first.summary.notified == 1, "first run should notify")
    try expect(second.summary.notified == 0, "second run should not re-notify")
    try expect(second.summary.deduped == 1, "second run should report dedupe")
    try expect(capturing.captured.count == 1, "emitter should fire exactly once across both runs")
}

func testCoordinatorDoesNotEmitForSuppressedEvents() throws {
    let dedupeDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("wxpn-coord-suppress-\(UUID().uuidString)", isDirectory: true)
    let capturing = CapturingNotifier()
    let coordinator = NotificationCoordinator(
        dedupeStore: DedupeStore(directory: dedupeDir),
        emitter: capturing
    )

    // Empty config => everything suppressed.
    let config = RuleConfig.empty
    let events = [
        makeEvent(sourceRecordId: "r1", chatTitle: "导师", sender: "导师", groupName: nil, bodyPreview: "在吗")
    ]

    let result = try coordinator.process(events: events, config: config)

    try expect(result.summary.notified == 0, "empty config should notify nothing")
    try expect(result.summary.suppressed == 1, "should suppress everything")
    try expect(capturing.captured.isEmpty, "no notification should be emitted for suppressed events")
}

func testEmittedNotificationCarriesGroupIdempotencyKey() throws {
    // Sanity: the sourceRecordId on EmittedNotification lets a caller correlate
    // an emitted notification back to its source record for logging/click.
    let event = makeEvent(
        sourceRecordId: "record-777",
        chatTitle: "导师",
        sender: "导师",
        groupName: nil,
        bodyPreview: "内容"
    )
    let config = RuleConfig(directContacts: ["导师"])
    let decision = RuleEngine.decide(event: event, config: config)
    let formatted = NotificationFormatter.format(event: event, decision: decision, config: config)

    try expect(formatted.sourceRecordId == "record-777", "emitted notification should carry source record id")
}

let tests: [(String, () throws -> Void)] = [
    ("candidate path order", testCandidatePathsPreferSequoiaGroupContainerThenLegacyDarwinPath),
    ("candidate path de-duplication", testCandidatePathsRemoveDuplicates),
    ("Info.plist metadata parsing", testParsesBundleIdentifierAndVersionFromInfoPlistData),
    ("Info.plist missing version", testTreatsMissingVersionAsNil),
    ("SQLite schema fixture inspection", testSchemaInspectorReadsFixtureTablesAndColumns),
    ("SQLite missing database error", testSchemaInspectorReportsMissingDatabase),
    ("payload XML fixture parsing", testPayloadParserParsesXMLFixture),
    ("payload binary fixture parsing", testPayloadParserParsesBinaryFixture),
    ("payload missing optional keys", testPayloadParserToleratesMissingOptionalKeys),
    ("payload invalid data error", testPayloadParserRejectsInvalidData),
    ("payload nested dict flattening", testPayloadParserFlattensNestedDictFields),
    ("direct WeChat event fixture", testDirectChatFixtureExtractsNormalizedWeChatEvent),
    ("group WeChat event fixture", testGroupChatFixtureExtractsNormalizedWeChatEvent),
    ("nested WeChat payload extraction", testNestedWeChatPayloadExtractsRealFields),
    ("custom calibration mapping", testConfiguredCalibrationMappingExtractsCustomFields),
    ("calibration store round trip", testCalibrationStoreSavesAndLoadsMapping),
    ("calibration store config override", testCalibrationStoreDefaultDirectoryHonorsEnvironmentOverride),
    ("notification record reader fixture", testNotificationRecordReaderReadsLatestPayloadFixture),
    ("full disk access stable path", testFullDiskAccessGuideUsesStableUserApplicationsPath),
    ("full disk access guide formatting", testFullDiskAccessGuideFormatterIncludesVerificationCommand),
    ("calibration argument parser mapping", testCalibrationArgumentParserBuildsMappingFromFlags),
    ("calibration argument parser missing value", testCalibrationArgumentParserRejectsMissingValue),
    ("event formatter raw redaction", testEventSummaryFormatterRedactsRawFieldValues),
    ("rule direct contact allowlisted", testRuleEngineNotifiesAllowlistedDirectContact),
    ("rule unknown direct contact suppressed", testRuleEngineSuppressesUnknownDirectContact),
    ("rule group important member notify", testRuleEngineNotifiesGroupImportantMember),
    ("rule group non-important suppressed", testRuleEngineSuppressesGroupNonImportantMember),
    ("rule keyword override notify", testRuleEngineKeywordOverrideNotifiesAcrossChatTypes),
    ("rule group always-notify", testRuleEngineGroupAlwaysNotifyOverridesMemberCheck),
    ("rule notify-all mode", testRuleEngineNotifyAllOverridesAllowlistRules),
    ("rule direct contact substring match", testRuleEngineDirectContactMatchesBySubstring),
    ("rule group member substring match", testRuleEngineGroupImportantMemberMatchesBySubstring),
    ("rule substring match case insensitive", testRuleEngineSubstringMatchIsCaseInsensitive),
    ("rule block keyword suppresses contact", testRuleEngineBlockKeywordSuppressesAllowlistedContact),
    ("rule block keyword beats allow keyword", testRuleEngineBlockKeywordBeatsAllowKeyword),
    ("rule block keyword beats notifyAll", testRuleEngineBlockKeywordBeatsNotifyAll),
    ("rule block keyword case insensitive", testRuleEngineBlockKeywordCaseInsensitive),
    ("rule config store round trip", testRuleConfigStoreSavesAndLoadsConfig),
    ("rule config store empty default", testRuleConfigStoreReturnsEmptyWhenNoFile),
    ("rule config missing notifyAll default", testRuleConfigDecodesMissingNotifyAllAsFalse),
    ("rule config missing blockKeywords default", testRuleConfigDecodesMissingBlockKeywordsAsEmpty),
    ("rule config block keywords round trip", testRuleConfigStoreRoundTripsBlockKeywords),
    ("dedupe store records seen ids", testDedupeStoreRecordsAndDetectsSeenIds),
    ("dedupe store prefers req.iden key", testDedupeStorePrefersReqIdenAsKey),
    ("rule argument parser builds config", testRuleArgumentParserBuildsConfigFromFlags),
    ("rule argument parser always-notify group", testRuleArgumentParserParsesAlwaysNotifyGroup),
    ("rule argument parser notify-all", testRuleArgumentParserParsesNotifyAll),
    ("rule argument parser block keyword", testRuleArgumentParserParsesBlockKeyword),
    ("rule argument parser rejects unknown flag", testRuleArgumentParserRejectsUnknownFlag),
    ("applescript notifier body not dropped", testAppleScriptNotifierScriptIncludesBodyNotJustTitle),
    ("applescript notifier escapes quotes and control chars", testAppleScriptNotifierScriptEscapesQuotesAndControlChars),
    ("formatter direct chat redacted body", testFormatterDirectChatRedactedBody),
    ("formatter group chat sender subtitle", testFormatterGroupChatWithSenderSubtitle),
    ("coordinator emits only notify+new", testCoordinatorEmitsOnlyForNotifyAndNewEvents),
    ("coordinator dedupes repeated event", testCoordinatorDedupesRepeatedNotifyEvent),
    ("coordinator suppress emits nothing", testCoordinatorDoesNotEmitForSuppressedEvents),
    ("emitted notification carries record id", testEmittedNotificationCarriesGroupIdempotencyKey)
]

var failures: [String] = []
for (name, test) in tests {
    do {
        try test()
        print("PASS \(name)")
    } catch {
        failures.append("FAIL \(name): \(error)")
    }
}

if !failures.isEmpty {
    failures.forEach { print($0) }
    exit(1)
}

print("All self-tests passed")
