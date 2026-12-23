import Foundation

enum CompanionDeepLink: Equatable {
    struct SettingsLink {
        let titleKey: String
        let address: String
        let detailKey: String?
    }

    private enum Route: String {
        case show
        case chat
        case newChat = "new-chat"
        case codex
        case prompt
        case conversation
        case conversationURL = "chatgpt.com"

        var settingsLink: SettingsLink {
            let titleKey: String
            let path: String
            switch self {
            case .show: (titleKey, path) = ("Показать текущий режим", "")
            case .chat: (titleKey, path) = ("Открыть ChatGPT", "")
            case .newChat: (titleKey, path) = ("Начать новый чат", "")
            case .codex: (titleKey, path) = ("Открыть Codex", "")
            case .prompt: (titleKey, path) = ("Вставить в текущий чат", CompanionDeepLink.promptExampleQuery)
            case .conversation: (titleKey, path) = ("Открыть разговор", "/<id>")
            case .conversationURL: (titleKey, path) = ("Альтернативный шаблон", "/c/<id>")
            }
            let detailKey: String?
            switch self {
            case .newChat: detailKey = "Если есть черновик, приложение попросит подтвердить переход."
            case .conversation: detailKey = "Замените <id> идентификатором после /c/ в ссылке ChatGPT."
            default: detailKey = nil
            }
            return SettingsLink(titleKey: titleKey, address: "\(CompanionDeepLink.scheme)://\(rawValue)\(path)",
                                detailKey: detailKey)
        }
    }

    private static let scheme = "companionchat"
    private static let promptExampleQuery = "?text=Hello"
    static let commandLinks = [Route.show, .chat, .newChat, .codex].map(\.settingsLink)
    static let promptLinks: [SettingsLink] = {
        let prompt = Route.prompt.settingsLink
        let newChatPrompt = Route.newChat.settingsLink.address + promptExampleQuery
        return [
            prompt,
            SettingsLink(titleKey: "Отправить в текущий чат", address: prompt.address + "&send=true", detailKey: nil),
            SettingsLink(titleKey: "Вставить в новый чат", address: newChatPrompt, detailKey: nil),
            SettingsLink(titleKey: "Отправить в новый чат", address: newChatPrompt + "&send=true", detailKey: nil)
        ]
    }()
    static let conversationLinks = [Route.conversation, .conversationURL].map(\.settingsLink)
    static let settingsLinks = commandLinks + promptLinks + conversationLinks

    case show
    case chat
    case newChat
    case newChatWithPrompt(text: String, sendImmediately: Bool)
    case codex
    case prompt(text: String, sendImmediately: Bool)
    case conversation(URL)

    @MainActor
    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme, scheme.lowercased() == Self.scheme,
              let host = components.percentEncodedHost,
              let route = Route(rawValue: host.lowercased()) else { return nil }
        let path = components.percentEncodedPath

        if route == .prompt || (route == .newChat && components.percentEncodedQuery != nil) {
            guard path.isEmpty, let query = components.percentEncodedQuery,
                  url.absoluteString == "\(scheme)://\(host)?\(query)",
                  let items = components.percentEncodedQueryItems,
                  let prompt = Self.parsePrompt(items) else { return nil }
            self = route == .newChat
                ? .newChatWithPrompt(text: prompt.text, sendImmediately: prompt.sendImmediately)
                : .prompt(text: prompt.text, sendImmediately: prompt.sendImmediately)
            return
        }

        // Require only an authority host and path. In particular, even an empty port or query is invalid.
        guard url.absoluteString == "\(scheme)://\(host)\(path)" else { return nil }

        let isRoot = path.isEmpty || path == "/"
        switch route {
        case .show where isRoot:
            self = .show
        case .chat where isRoot:
            self = .chat
        case .newChat where isRoot:
            self = .newChat
        case .codex where isRoot:
            self = .codex
        case .conversation, .conversationURL:
            let chatPath = route == .conversation ? "/c\(path)" : path
            guard let address = URL(string: "https://chatgpt.com\(chatPath)"),
                  let conversation = ChatWebView.conversationURL(from: address) else { return nil }
            self = .conversation(conversation)
        default:
            return nil
        }
    }

    private static func parsePrompt(_ items: [URLQueryItem]) -> (text: String, sendImmediately: Bool)? {
        let names = Set(items.map(\.name))
        guard names.count == items.count,
              names == ["text"] || names == ["text", "send"],
              let encodedText = items.first(where: { $0.name == "text" })?.value,
              let text = encodedText.removingPercentEncoding,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let sendImmediately: Bool
        if let send = items.first(where: { $0.name == "send" }) {
            switch send.value {
            case "true": sendImmediately = true
            case "false": sendImmediately = false
            default: return nil
            }
        } else {
            sendImmediately = false
        }
        return (text, sendImmediately)
    }
}
