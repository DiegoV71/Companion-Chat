enum ChatTranscriptFollow {
    static let script = """
    (() => {
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;

        const bottomTolerance = 32;
        let scroller;
        let content;
        let following = false;
        let lastTop = 0;
        let lastEnd = 0;

        const resize = new ResizeObserver(update);

        function update() {
            const next = document.querySelector('.thread-scroll-container');
            if (next !== scroller) {
                scroller = next;
                content = undefined;
                following = false;
                lastTop = 0;
                lastEnd = 0;
                resize.disconnect();
                if (scroller) resize.observe(scroller);
            }
            if (!scroller || !scroller.clientHeight) return;
            if (content !== scroller.firstElementChild) {
                if (content) resize.unobserve(content);
                content = scroller.firstElementChild;
                if (content) resize.observe(content);
            }

            const end = Math.max(0, scroller.scrollHeight - scroller.clientHeight);
            const top = Math.max(0, scroller.scrollTop);
            if (end - top <= bottomTolerance) {
                following = true;
            } else if (top < lastTop - 1) {
                following = false;
            }

            if (following && end > lastEnd) {
                scroller.scrollTo({ top: end, behavior: 'instant' });
            }
            lastTop = Math.max(0, scroller.scrollTop);
            lastEnd = end;
        }

        document.addEventListener('scroll', event => {
            if (event.target === scroller) update();
        }, { capture: true, passive: true });
        // Streaming can update text without replacing a node. Observe both cases
        // without waiting for an animation frame in the inactive panel.
        new MutationObserver(update).observe(document, {
            childList: true, characterData: true, subtree: true
        });
        update();
    })();
    """
}
