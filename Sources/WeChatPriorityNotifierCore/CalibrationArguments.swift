import Foundation

public enum CalibrationArgumentError: Error, CustomStringConvertible, Equatable {
    case missingValue(String)
    case unknownFlag(String)

    public var description: String {
        switch self {
        case .missingValue(let flag):
            "missing value for \(flag)"
        case .unknownFlag(let flag):
            "unknown calibration flag \(flag)"
        }
    }
}

public enum CalibrationArgumentParser {
    public static func parseMapping(_ arguments: [String]) throws -> WeChatCalibrationMapping {
        var values: [String: String] = [
            "--direct-chat-title": WeChatCalibrationMapping.default.directChatTitleKey,
            "--direct-sender": WeChatCalibrationMapping.default.directSenderKey,
            "--group-name": WeChatCalibrationMapping.default.groupNameKey,
            "--group-sender": WeChatCalibrationMapping.default.groupSenderKey,
            "--body": WeChatCalibrationMapping.default.bodyKey
        ]

        var index = arguments.startIndex
        while index < arguments.endIndex {
            let flag = arguments[index]
            guard values.keys.contains(flag) else {
                throw CalibrationArgumentError.unknownFlag(flag)
            }

            let valueIndex = arguments.index(after: index)
            guard valueIndex < arguments.endIndex else {
                throw CalibrationArgumentError.missingValue(flag)
            }

            let value = arguments[valueIndex]
            guard !value.hasPrefix("--") else {
                throw CalibrationArgumentError.missingValue(flag)
            }

            values[flag] = value
            index = arguments.index(after: valueIndex)
        }

        return WeChatCalibrationMapping(
            directChatTitleKey: values["--direct-chat-title"]!,
            directSenderKey: values["--direct-sender"]!,
            groupNameKey: values["--group-name"]!,
            groupSenderKey: values["--group-sender"]!,
            bodyKey: values["--body"]!
        )
    }
}
