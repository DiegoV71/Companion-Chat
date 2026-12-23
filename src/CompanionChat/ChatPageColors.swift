import AppKit

struct ChatPageColors {
    let backgroundColor: NSColor?
    let foregroundColor: NSColor?

    static let messageName = "companionChatPageColors"

    static func decode(_ body: Any) -> ChatPageColors? {
        guard let colors = body as? [Any], colors.count == 2 else { return nil }
        return ChatPageColors(backgroundColor: color(from: colors[0]), foregroundColor: color(from: colors[1]))
    }

    private static func color(from value: Any) -> NSColor? {
        guard let channels = value as? [Double], channels.count == 4,
              channels.allSatisfy({ (0...255).contains($0) }), channels[3] > 0 else { return nil }
        return NSColor(
            srgbRed: channels[0] / 255, green: channels[1] / 255,
            blue: channels[2] / 255, alpha: channels[3] / 255
        )
    }

    static let script = """
    (() => {
        if (location.origin !== 'https://chatgpt.com' && location.origin !== 'https://www.chatgpt.com') return;
        const canvas = document.createElement('canvas');
        canvas.width = canvas.height = 1;
        const context = canvas.getContext('2d', { willReadFrequently: true });
        if (!context) return;

        let lastMessage;
        let scheduled = false;

        function pixel() {
            return Array.from(context.getImageData(0, 0, 1, 1).data);
        }

        function sample() {
            scheduled = false;
            if (!document.body) return;
            const field = document.getElementById('prompt-textarea');
            const surface = field?.closest('main') ?? document.querySelector('main') ?? document.body;
            let background = null;
            context.clearRect(0, 0, 1, 1);
            context.globalCompositeOperation = 'destination-over';
            for (let element = surface; element; element = element.parentElement) {
                context.fillStyle = getComputedStyle(element).backgroundColor;
                context.fillRect(0, 0, 1, 1);
                const channels = pixel();
                if (channels[3] === 255) {
                    background = channels;
                    break;
                }
            }
            context.globalCompositeOperation = 'source-over';
            context.clearRect(0, 0, 1, 1);
            context.fillStyle = getComputedStyle(surface).color;
            context.fillRect(0, 0, 1, 1);
            const foreground = pixel();

            const colors = [background, foreground];
            const message = JSON.stringify(colors);
            if (message !== lastMessage) {
                lastMessage = message;
                const rootStyle = document.documentElement.style;
                const trackColor = '--companion-chat-scrollbar-surface';
                if (background) {
                    rootStyle.setProperty(trackColor, `rgb(${background[0]} ${background[1]} ${background[2]})`);
                } else {
                    rootStyle.removeProperty(trackColor);
                }
                window.webkit.messageHandlers.\(messageName).postMessage(colors);
            }
        }

        function schedule() {
            if (scheduled) return;
            scheduled = true;
            requestAnimationFrame(sample);
        }

        new MutationObserver(schedule).observe(document, {
            subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'style', 'id', 'data-theme']
        });
        matchMedia('(prefers-color-scheme: dark)').addEventListener('change', schedule);
        window.addEventListener('resize', schedule);
        window.addEventListener('load', schedule, { once: true });
        schedule();
    })();
    """
}
