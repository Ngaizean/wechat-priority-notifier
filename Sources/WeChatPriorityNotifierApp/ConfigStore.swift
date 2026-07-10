import Foundation
import SwiftUI
import Combine
import WeChatPriorityNotifierCore

/// Observable wrapper around `RuleConfigStore` so the settings window and the
/// monitor engine share one source of truth and edits persist immediately.
@MainActor
final class ConfigStore: ObservableObject {
    @Published var config: RuleConfig

    private let store: RuleConfigStore

    /// Invoked after the config is mutated and persisted. Wired by the app
    /// layer (AppState) so the monitor can re-prime its dedupe store — this is
    /// what stops a newly-added contact from triggering notifications for
    /// messages that arrived BEFORE the contact was added.
    var onConfigChanged: (() -> Void)?

    init(store: RuleConfigStore = RuleConfigStore()) {
        self.store = store
        self.config = (try? store.load()) ?? .empty
    }

    func save() {
        do {
            try store.save(config)
        } catch {
            // Surface as a non-fatal alert in the settings window.
            print("ConfigStore save failed: \(error)")
        }
    }

    /// Apply an in-place mutation to the config and persist it. Because
    /// `RuleConfig` fields are `var`, mutators touch only the field they own
    /// instead of rebuilding the whole struct.
    func update(_ transform: (inout RuleConfig) -> Void) {
        transform(&config)
        save()
        onConfigChanged?()
    }

    // MARK: - Convenience mutators for UI bindings

    func addDirectContact(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !config.directContacts.contains(trimmed) else { return }
        update { $0.directContacts.append(trimmed) }
    }

    func removeDirectContact(_ name: String) {
        update { $0.directContacts.removeAll { $0 == name } }
    }

    func addKeyword(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !config.keywords.contains(trimmed) else { return }
        update { $0.keywords.append(trimmed) }
    }

    func removeKeyword(_ keyword: String) {
        update { $0.keywords.removeAll { $0 == keyword } }
    }

    func addBlockKeyword(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !config.blockKeywords.contains(trimmed) else { return }
        update { $0.blockKeywords.append(trimmed) }
    }

    func removeBlockKeyword(_ keyword: String) {
        update { $0.blockKeywords.removeAll { $0 == keyword } }
    }

    func addGroup(_ rule: GroupRule) {
        guard config.groups.contains(where: { $0.name == rule.name }) == false else { return }
        update { $0.groups.append(rule) }
    }

    func removeGroup(named name: String) {
        update { $0.groups.removeAll { $0.name == name } }
    }

    func setNotifyAll(_ value: Bool) {
        update { $0.notifyAll = value }
    }

    func setBodyDisplayMode(_ mode: BodyDisplayMode) {
        update { $0.bodyDisplayMode = mode }
    }
}
