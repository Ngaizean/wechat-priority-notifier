import Foundation

public enum RuleArgumentError: Error, CustomStringConvertible, Equatable {
    case missingValue(String)
    case unknownFlag(String)
    case invalidGroupRule(String)

    public var description: String {
        switch self {
        case .missingValue(let flag):
            "missing value for \(flag)"
        case .unknownFlag(let flag):
            "unknown rules flag \(flag)"
        case .invalidGroupRule(let raw):
            "invalid --group value: \(raw). Expected 'name' or 'name:member1,member2' or 'name:member1,member2:always'"
        }
    }
}

/// Parses `rules save` flags into a `RuleConfig`.
///
/// Supported flags (all repeatable unless noted):
/// - `--direct-contact <name>`
/// - `--group <rule>`  where `<rule>` is `name`, `name:member1,member2`, or `name:members:always`
/// - `--keyword <text>`            (allow keyword: body hit forces a notify)
/// - `--block-keyword <text>`      (block keyword: body hit forces a suppress, highest priority)
/// - `--body-mode visible|redacted`
/// - `--notify-all`
public enum RuleArgumentParser {
    public static func parseConfig(_ arguments: [String]) throws -> RuleConfig {
        var notifyAll = false
        var directContacts: [String] = []
        var groups: [GroupRule] = []
        var keywords: [String] = []
        var blockKeywords: [String] = []
        var bodyMode: BodyDisplayMode = .redacted

        var index = arguments.startIndex
        while index < arguments.endIndex {
            let flag = arguments[index]
            let valueIndex = arguments.index(after: index)

            switch flag {
            case "--direct-contact":
                let value = try nextValue(arguments: arguments, at: valueIndex, flag: flag)
                directContacts.append(value)
                index = arguments.index(after: valueIndex)
            case "--group":
                let value = try nextValue(arguments: arguments, at: valueIndex, flag: flag)
                groups.append(try parseGroupRule(value))
                index = arguments.index(after: valueIndex)
            case "--keyword":
                let value = try nextValue(arguments: arguments, at: valueIndex, flag: flag)
                keywords.append(value)
                index = arguments.index(after: valueIndex)
            case "--block-keyword":
                let value = try nextValue(arguments: arguments, at: valueIndex, flag: flag)
                blockKeywords.append(value)
                index = arguments.index(after: valueIndex)
            case "--notify-all":
                notifyAll = true
                index = valueIndex
            case "--body-mode":
                let value = try nextValue(arguments: arguments, at: valueIndex, flag: flag)
                guard let mode = BodyDisplayMode(rawValue: value) else {
                    throw RuleArgumentError.unknownFlag("--body-mode \(value)")
                }
                bodyMode = mode
                index = arguments.index(after: valueIndex)
            default:
                throw RuleArgumentError.unknownFlag(flag)
            }
        }

        return RuleConfig(
            version: 1,
            notifyAll: notifyAll,
            directContacts: directContacts,
            groups: groups,
            keywords: keywords,
            blockKeywords: blockKeywords,
            bodyDisplayMode: bodyMode
        )
    }

    private static func nextValue(
        arguments: [String],
        at index: Int,
        flag: String
    ) throws -> String {
        guard index < arguments.endIndex else {
            throw RuleArgumentError.missingValue(flag)
        }
        let value = arguments[index]
        guard value.hasPrefix("--") == false else {
            throw RuleArgumentError.missingValue(flag)
        }
        return value
    }

    /// Accepts `name`, `name:members`, or `name:members:always`.
    /// Members is a comma-separated list. Use empty members for none.
    private static func parseGroupRule(_ raw: String) throws -> GroupRule {
        let parts = raw.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        let name = String(parts[0])
        guard name.isEmpty == false else {
            throw RuleArgumentError.invalidGroupRule(raw)
        }

        if parts.count == 1 {
            return GroupRule(name: name)
        }

        let membersPart = String(parts[1])
        let members = membersPart.split(separator: ",").map { String($0) }.filter { !$0.isEmpty }

        let alwaysNotify: Bool
        if parts.count == 3 {
            alwaysNotify = String(parts[2]).lowercased() == "always"
        } else {
            alwaysNotify = false
        }

        return GroupRule(name: name, importantMembers: members, alwaysNotify: alwaysNotify)
    }
}
