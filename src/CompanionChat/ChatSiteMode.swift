enum ChatSiteMode {
    static let messageName = "companionChatSiteMode"

    static let script = """
    (() => {
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;
        if (typeof BroadcastChannel !== 'function') return;

        const preference = 'codex_app_mode';
        const channel = new BroadcastChannel('codex:preference-cookies');
        const chat = 'STEPS_PROSE';
        const codex = 'STEPS_COMMANDS';
        let lastMode;

        function mode() {
            const value = document.cookie.split(';').map(part => part.trim())
                .find(part => part.startsWith(preference + '='))?.slice(preference.length + 1);
            if (value === chat || value === codex) return value;
            const label = document.querySelector('[aria-label^="Switch mode, current mode:"]')
                ?.getAttribute('aria-label');
            if (label === 'Switch mode, current mode: Codex') return codex;
            if (label === 'Switch mode, current mode: ChatGPT') return chat;
            return null;
        }

        function report() {
            const current = mode();
            if (!current || current === lastMode) return;
            lastMode = current;
            window.webkit.messageHandlers.\(messageName).postMessage(current === codex);
        }

        channel.addEventListener('message', event => {
            if (event.data === preference) report();
        });
        window.addEventListener('pageshow', report);
        document.addEventListener('DOMContentLoaded', report, { once: true });

        globalThis.companionChatSetSiteMode = enabled => {
            if (!mode()) return false;
            const next = enabled ? codex : chat;
            document.cookie = `${preference}=${next}; Path=/; Secure; SameSite=Lax; Max-Age=31536000`;
            if (mode() !== next) return false;
            // The website also listens in this document, using its own channel object.
            channel.postMessage(preference);
            report();
            return true;
        };
        report();
    })();
    """
}
