import Foundation
import HeidrunMessages

extension BlockList {
    /// The list behind Settings → Privacy and every connection.
    static let shared = BlockList(defaults: AppDataEnvironment.defaults)
}

extension MessageFilter.Switches {
    /// Settings → Privacy as currently stored.
    init(defaults: UserDefaults) {
        self.init(
            refusesMessages: defaults.bool(forKey: AppStorageKeys.refusePrivateMessages),
            refusesInvitations: defaults.bool(forKey: AppStorageKeys.refuseChatInvitations),
            autoReply: defaults.bool(forKey: AppStorageKeys.autoReplyEnabled)
                ? defaults.string(forKey: AppStorageKeys.autoReplyText)
                : nil
        )
    }
}
