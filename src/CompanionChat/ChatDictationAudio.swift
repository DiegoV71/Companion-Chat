import Foundation

enum ChatDictationAudio {
    static let preferenceKey = "dictationEchoCancellationEnabled"
    static let preferencesChanged = Notification.Name("CompanionChatDictationAudioPreferencesChanged")

    static var script: String {
        let enabled = UserDefaults.standard.bool(forKey: preferenceKey)
        return """
    ((initialEchoCancellation) => {
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;
        const buttonSelector = 'button[data-testid="composer-speech-button"], button[aria-label="Dictate"]';
        let dictationDeadline = -Infinity;

        globalThis.companionStartDictation = () => {
            if (location.pathname.startsWith('/codex') || document.querySelector('dialog[open], [aria-modal="true"]')) return;
            const button = [...document.querySelectorAll(`main form :is(${buttonSelector})`)]
                .find(candidate => !candidate.disabled && candidate.getAttribute('aria-disabled') !== 'true' &&
                    candidate.getClientRects().length && getComputedStyle(candidate).visibility === 'visible');
            if (!button) return;
            dictationDeadline = performance.now() + 1500;
            button.click();
        };

        const devices = navigator.mediaDevices;
        if (!devices?.getSupportedConstraints()?.echoCancellation) return;

        const prototype = Object.getPrototypeOf(devices);
        const getUserMedia = prototype.getUserMedia;
        let echoCancellation = initialEchoCancellation;

        globalThis.companionSetDictationEchoCancellation = enabled => {
            echoCancellation = enabled === true;
        };

        window.addEventListener('click', event => {
            if (!event.isTrusted) return;
            const isDictation = event.target instanceof Element &&
                event.target.closest(buttonSelector);
            dictationDeadline = isDictation ? performance.now() + 1500 : -Infinity;
        }, { capture: true, passive: true });

        prototype.getUserMedia = function (constraints) {
            // Apply at most once per click. A later voice or camera request uses
            // the constraints supplied by the page.
            const isDictation = performance.now() < dictationDeadline;
            dictationDeadline = -Infinity;
            if (!isDictation || !constraints?.audio || constraints.video) {
                return Reflect.apply(getUserMedia, this, arguments);
            }
            const audio = typeof constraints.audio === 'object' ? constraints.audio : {};
            const dictationConstraints = {
                ...constraints, audio: { ...audio, echoCancellation: { exact: echoCancellation } }
            };
            return Reflect.apply(getUserMedia, this, [dictationConstraints]).catch(error => {
                if (error.name !== 'OverconstrainedError' || error.constraint !== 'echoCancellation') {
                    throw error;
                }
                return Reflect.apply(getUserMedia, this, [constraints]);
            });
        };
    })(\(enabled));
    """
    }
}
