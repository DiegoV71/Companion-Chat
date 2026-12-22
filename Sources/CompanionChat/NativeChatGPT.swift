import AppKit

@MainActor
struct NativeChatGPT {
    private static let supportedBundleIDs = ["com.openai.codex", "com.openai.chat"]

    private let applicationURL: URL
    private let bundleIdentifier: String

    static func installedApplication() -> NativeChatGPT? {
        let workspace = NSWorkspace.shared
        for identifier in supportedBundleIDs {
            guard let url = workspace.urlForApplication(withBundleIdentifier: identifier),
                  Bundle(url: url)?.bundleIdentifier == identifier,
                  (try? url.checkResourceIsReachable()) == true else { continue }
            return NativeChatGPT(applicationURL: url, bundleIdentifier: identifier)
        }
        return nil
    }

    var icon: NSImage {
        NSWorkspace.shared.icon(forFile: applicationURL.path)
    }

    func openConversation(_ url: URL) async throws {
        let destination = try Self.destination(for: url, in: Bundle(url: applicationURL))
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.allowsRunningApplicationSubstitution = false
        let application = try await NSWorkspace.shared.open(
            [destination], withApplicationAt: applicationURL, configuration: configuration
        )
        guard application.bundleIdentifier == bundleIdentifier else {
            throw OpenConversationError.wrongApplication
        }
    }

    static func destination(for url: URL, in bundle: Bundle?) throws -> URL {
        guard let conversation = ChatWebView.conversationURL(from: url) else {
            throw OpenConversationError.invalidConversation
        }

        let segments = conversation.path.split(separator: "/")
        guard segments.first == "local" else { return conversation }
        guard segments.count == 2, UUID(uuidString: String(segments[1])) != nil,
              let deepLink = URL(string: "codex://threads/\(segments[1])") else {
            throw OpenConversationError.invalidConversation
        }
        let urlTypes = bundle?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        guard urlTypes.contains(where: {
            ($0["CFBundleURLSchemes"] as? [String])?.contains(where: { $0.lowercased() == "codex" }) == true
        }) else {
            throw OpenConversationError.wrongApplication
        }
        return deepLink
    }

    private enum OpenConversationError: LocalizedError {
        case invalidConversation
        case wrongApplication

        var errorDescription: String? {
            switch self {
            case .invalidConversation:
                return L10n.text("У текущего разговора нет обычной ссылки ChatGPT.")
            case .wrongApplication:
                return L10n.text("macOS не передала ссылку установленному ChatGPT.")
            }
        }
    }
}
