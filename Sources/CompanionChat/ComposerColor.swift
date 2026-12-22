import AppKit

struct ComposerColor {
    let backgroundColor: NSColor?
    let foregroundColor: NSColor?

    static let messageName = "companionComposerColor"

    static func decode(_ body: Any) -> ComposerColor? {
        guard let colors = body as? [Any], colors.count == 2 else { return nil }
        return ComposerColor(backgroundColor: color(from: colors[0]), foregroundColor: color(from: colors[1]))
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
            const field = document.getElementById('prompt-textarea');
            let background = null;
            let foreground = null;
            if (field) {
                context.clearRect(0, 0, 1, 1);
                context.globalCompositeOperation = 'destination-over';
                for (let element = field; element; element = element.parentElement) {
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
                context.fillStyle = getComputedStyle(field).color;
                context.fillRect(0, 0, 1, 1);
                foreground = pixel();
            }

            const colors = [background, foreground];
            const message = JSON.stringify(colors);
            if (message !== lastMessage) {
                lastMessage = message;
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
