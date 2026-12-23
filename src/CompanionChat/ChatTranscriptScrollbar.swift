enum ChatTranscriptScrollbar {
    static let script = """
    (() => {
        if (!['https://chatgpt.com', 'https://www.chatgpt.com'].includes(location.origin)) return;
        const contrast = matchMedia('(prefers-contrast: more)');
        const selector = '.thread-scroll-container';
        const marker = 'data-companion-chat-transcript';
        let scroller;
        let previousWidth;
        let pendingFrame;
        let drag;

        const thumb = document.createElement('div');
        thumb.setAttribute('aria-hidden', 'true');
        thumb.setAttribute('data-companion-chat-scroll-thumb', '');
        thumb.style.cssText = `
            all: initial; position: fixed; z-index: 20; display: none; top: 0; left: 0;
            box-sizing: border-box; width: 9px; border: 2px solid transparent;
            border-radius: 999px; background: rgb(127 127 127 / 78%);
            color: inherit; background-color: color-mix(in srgb, currentColor 44%, transparent);
            background-clip: padding-box;
            touch-action: none; user-select: none;
        `;

        const resize = new ResizeObserver(schedule);

        function connect(next) {
            if (next === scroller) return;
            if (scroller) {
                scroller.removeAttribute(marker);
                if (previousWidth.value) {
                    scroller.style.setProperty('scrollbar-width', previousWidth.value, previousWidth.priority);
                } else {
                    scroller.style.removeProperty('scrollbar-width');
                }
                resize.disconnect();
            }
            scroller = next;
            drag = null;
            if (!scroller) {
                thumb.remove();
                return;
            }
            previousWidth = {
                value: scroller.style.getPropertyValue('scrollbar-width'),
                priority: scroller.style.getPropertyPriority('scrollbar-width')
            };
            scroller.style.setProperty('scrollbar-width', 'none', 'important');
            scroller.setAttribute(marker, '');
            resize.observe(scroller);
            for (const child of scroller.children) resize.observe(child);
            document.documentElement.append(thumb);
        }

        function track() {
            const rect = scroller.getBoundingClientRect();
            const top = Math.max(0, rect.top) + 2;
            const bottom = Math.min(innerHeight, rect.bottom) - 2;
            const height = Math.max(0, bottom - top);
            const range = scroller.scrollHeight - scroller.clientHeight;
            const length = Math.min(height, Math.max(26, height * scroller.clientHeight / scroller.scrollHeight));
            return { x: Math.min(innerWidth, rect.right) - 10, top, range, length, travel: height - length };
        }

        function refresh() {
            pendingFrame = undefined;
            let next = contrast.matches ? null : document.querySelector(selector);
            if (next && next !== scroller && getComputedStyle(next).scrollbarWidth === 'none') next = null;
            connect(next);
            if (!scroller) return;

            const { x, top, range, length, travel } = track();
            if (range <= 0 || travel <= 0 || !scroller.clientWidth) {
                thumb.style.display = 'none';
                return;
            }
            const progress = Math.max(0, Math.min(1, scroller.scrollTop / range));
            thumb.style.display = 'block';
            thumb.style.transform = `translate(${x}px, ${top + progress * travel}px)`;
            thumb.style.height = `${length}px`;
        }

        function schedule() {
            if (pendingFrame === undefined) pendingFrame = requestAnimationFrame(refresh);
        }

        thumb.addEventListener('pointerdown', event => {
            if (event.button !== 0 || !scroller) return;
            event.preventDefault();
            thumb.setPointerCapture(event.pointerId);
            drag = { y: event.clientY, scroll: scroller.scrollTop };
        });
        thumb.addEventListener('pointermove', event => {
            if (!drag || !scroller) return;
            const { range, travel } = track();
            if (travel > 0) scroller.scrollTop = drag.scroll + (event.clientY - drag.y) * range / travel;
        });
        thumb.addEventListener('lostpointercapture', () => { drag = null; });
        thumb.addEventListener('wheel', event => {
            if (!scroller || event.ctrlKey) return;
            const scale = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? scroller.clientHeight : 1;
            scroller.scrollTop += event.deltaY * scale;
            event.preventDefault();
        }, { passive: false });

        document.addEventListener('scroll', schedule, { capture: true, passive: true });
        window.addEventListener('resize', schedule);
        contrast.addEventListener('change', schedule);
        new MutationObserver(schedule).observe(document, { childList: true, subtree: true });
        schedule();
    })();
    """
}
