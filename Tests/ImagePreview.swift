// From the repository root on macOS:
// mkdir -p .build && swiftc src/CompanionChat/ChatImagePreview.swift Tests/ImagePreview.swift -o .build/test-preview && .build/test-preview
import AppKit
import WebKit

// Compile the real page script without linking the app or creating a panel.
final class CompanionPanel: NSPanel {
    var frameBeforeImagePreview: NSRect?
}

final class ChatPageContainer: NSView {
    let loadingOverlay = NSView()
    func beginImagePreviewTransition(to size: NSSize) {}
    func endImagePreviewTransition() {}
}

@main
@MainActor
final class PreviewFixture: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var events: [Bool] = []

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fixture = PreviewFixture()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let controller = config.userContentController
        controller.add(fixture, contentWorld: .defaultClient, name: ChatImagePreview.messageName)
        controller.addUserScript(WKUserScript(source: ChatImagePreview.script, injectionTime: .atDocumentStart,
                                               forMainFrameOnly: true, in: .defaultClient))
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 600), configuration: config)
        view.navigationDelegate = fixture
        view.loadHTMLString("""
        <!doctype html>
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <main class="thread-scroll-container" style="height:200px; overflow:auto">
            <div style="height:1800px">Conversation</div>
        </main>
        <template>
            <div role="dialog">
                <img width="240" height="160" src="data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw==">
                <button>Fit</button><button aria-label="Close viewer">Close</button>
            </div>
        </template>
        """, baseURL: URL(string: "https://chatgpt.com/"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { print("Preview fixture timed out"); exit(1) }
        withExtendedLifetime(view) { app.run() }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let open = message.body as? Bool { events.append(open) }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let test = """
        // The hidden web view may suspend requestAnimationFrame.
        window.requestAnimationFrame = callback => setTimeout(callback, 8);
        window.cancelAnimationFrame = id => clearTimeout(id);
        function check(ok, message) { if (!ok) throw new Error(message); }
        const settle = opening => companionSettleImagePreview(innerWidth, innerHeight, opening);
        const dialog = () => document.querySelector('template').content.firstElementChild.cloneNode(true);
        const mask = '[data-companion-preview-covered],[data-companion-preview-closing]';
        const thread = document.querySelector('main');
        thread.scrollTop = 375;
        const first = dialog();
        document.body.append(first);
        await Promise.resolve();
        check(first.matches(mask), 'initial cover missing');
        check(await settle(true) && !first.matches(mask), 'initial cover stuck');

        // The gallery can replace the whole dialog without a native close/open pair.
        thread.scrollTop = 0;
        const replacement = dialog();
        first.replaceWith(replacement);
        await Promise.resolve();
        check(!replacement.matches(mask), 'replacement covered without a new transition');
        replacement.querySelector('[aria-label]').onclick = () => setTimeout(() => replacement.remove(), 80);
        companionCloseImagePreview();
        check(replacement.matches(mask), 'closing transition missing');
        check(await settle(false) && !replacement.isConnected, 'settled before delayed removal');
        check(thread.scrollTop === 375, 'lost original position across gallery change');

        thread.scrollTop = 641;
        const next = dialog();
        document.body.append(next);
        await Promise.resolve();
        await settle(true);
        thread.scrollTop = 12;
        next.remove();
        await Promise.resolve();
        const pending = settle(false);
        const reopened = dialog();
        document.body.append(reopened);
        await Promise.resolve();
        check(!await pending, 'superseded close completed');
        check(await settle(true) && !reopened.matches(mask), 'reopened image still covered');
        reopened.remove();
        await Promise.resolve();
        check(await settle(false) && thread.scrollTop === 641, 'lost position after rapid reopen');
        return true;
        """
        webView.callAsyncJavaScript(test, arguments: [:], in: nil, in: .defaultClient) { result in
            if case .failure(let error) = result { print((error as NSError).userInfo); exit(1) }
            guard self.events == [true, false, true, false, true, false] else {
                print("Unexpected viewer events", self.events)
                exit(1)
            }
            print("Preview passed: delayed close, gallery replacement, rapid reopen and scroll restoration")
            exit(0)
        }
    }
}
