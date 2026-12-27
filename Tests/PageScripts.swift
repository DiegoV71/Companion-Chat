// Run from the repository root with swift Tests/PageScripts.swift.
import AppKit
import WebKit

final class PageScriptTest: NSObject, WKNavigationDelegate {
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 600))

    func run() {
        view.navigationDelegate = self
        view.loadHTMLString("<!doctype html><body><main class='thread-scroll-container'></main></body>", baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        func source(_ name: String) throws -> String {
            try String(contentsOfFile: "src/CompanionChat/PageScripts/\(name).js", encoding: .utf8)
        }
        do {
            let test = try """
            function check(ok, message) { if (!ok) throw new Error(message); }
            const main = document.querySelector('main');
            const menu = '<button aria-label="More actions"></button>';
            const row = '<article><p>Answer</p><div class="turn-action-controls">' + menu + '</div></article>';
            const control = '[data-companion-response-start]';
            const surface = '[data-companion-bottom-sheet-surface]';
            const form = '<form><div style="border-radius:16px"><div contenteditable="true" class="ProseMirror"></div>' +
                '<button data-testid="composer-plus-btn"></button></div></form>';
            main.innerHTML = row.repeat(500) + '<p id="stream"></p><footer id="thread-bottom-container">' + form + '</footer>';
            const stopJump = (\(source("jumpToResponseStart")))('Jump');
            const stopComposer = (\(source("bottomSheetComposer")))();
            await Promise.resolve();
            check(main.querySelectorAll(control).length === 500, 'initial controls');
            check(main.querySelector(surface), 'initial composer');

            const stream = document.getElementById('stream');
            let scans = 0;
            const queryAll = document.querySelectorAll;
            document.querySelectorAll = function(selector) {
                scans++;
                return queryAll.call(this, selector);
            };
            const start = performance.now();
            for (let i = 0; i < 100; i++) {
                stream.textContent = 'Token ' + i;
                if (i % 5 === 0) stream.append(document.createElement('span'));
                await Promise.resolve();
            }
            const elapsed = performance.now() - start;
            delete document.querySelectorAll;
            check(scans === 0, 'streaming caused ' + scans + ' document scans');

            main.insertAdjacentHTML('beforeend', '<section>' + row + row + '</section>');
            await Promise.resolve();
            check(main.querySelectorAll(control).length === 502, 'batched answers');
            const actions = main.querySelector('.turn-action-controls');
            actions.replaceChildren();
            await Promise.resolve();
            check(!actions.querySelector(control), 'no menu');
            actions.innerHTML = '<button aria-haspopup="menu"></button>';
            await Promise.resolve();
            check(actions.querySelector(control), 'late menu');
            actions.querySelector(control).remove();
            await Promise.resolve();
            check(actions.querySelectorAll(control).length === 1, 'restore once');
            const replacement = main.cloneNode(false);
            main.append(replacement);
            replacement.append(actions.parentElement);
            let destination;
            replacement.scrollTo = options => { destination = options.top; };
            actions.querySelector(control).click();
            check(Number.isFinite(destination), 'jump targets the current scroll container');

            const footer = main.querySelector('footer');
            const old = footer.querySelector(surface);
            footer.outerHTML = '<div data-streamed-home-composer>' + form + '</div>';
            await Promise.resolve();
            check(!old.matches(surface) && main.querySelector(surface), 'replace composer');
            const button = main.querySelector('form button');
            const parent = button.parentNode;
            button.remove();
            await Promise.resolve();
            check(!main.querySelector(surface), 'remove controls');
            parent.append(button);
            await Promise.resolve();
            check(main.querySelector(surface), 'restore controls');
            stopJump();
            stopComposer();
            await Promise.resolve();
            check(!document.querySelector(control + ',' + surface + ',[data-companion-bottom-sheet-layout],style'), 'cleanup');
            return { scans, elapsed };
            """
            webView.callAsyncJavaScript(test, arguments: [:], in: nil, in: .defaultClient) { result in
                switch result {
                case .success(let value):
                    print("500 answers, 100 updates", value)
                    exit(0)
                case .failure(let error):
                    print(error as NSError)
                    exit(1)
                }
            }
        } catch {
            print(error)
            exit(1)
        }
    }
}

let app = NSApplication.shared
let test = PageScriptTest()
test.run()
DispatchQueue.main.asyncAfter(deadline: .now() + 20) { print("WebKit timed out"); exit(1) }
app.run()
