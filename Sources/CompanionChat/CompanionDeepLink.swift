import Foundation

enum CompanionDeepLink: Equatable {
    case show
    case chat
    case newChat
    case codex
    case conversation(URL)

    @MainActor
    init?(url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme, scheme.lowercased() == "companionchat",
              let host = components.percentEncodedHost else { return nil }
        let path = components.percentEncodedPath
        // Require only an authority host and path. In particular, even an empty port or query is invalid.
        guard url.absoluteString == "\(scheme)://\(host)\(path)" else { return nil }

        let route = host.lowercased()
        switch route {
        case "show" where path.isEmpty || path == "/":
            self = .show
        case "chat" where path.isEmpty || path == "/":
            self = .chat
        case "new-chat" where path.isEmpty || path == "/":
            self = .newChat
        case "codex" where path.isEmpty || path == "/":
            self = .codex
        case "conversation", "chatgpt.com":
            let chatPath = route == "conversation" ? "/c\(path)" : path
            guard let address = URL(string: "https://chatgpt.com\(chatPath)"),
                  let conversation = ChatWebView.conversationURL(from: address) else { return nil }
            self = .conversation(conversation)
        default:
            return nil
        }
    }
}
