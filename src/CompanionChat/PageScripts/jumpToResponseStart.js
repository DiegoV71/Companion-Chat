label => {
    const control = '[data-companion-response-start]';
    const more = 'button[data-testid="more-turn-actions-button"], button[aria-label="More actions"]';
    const scrollerSelector = '.thread-scroll-container';

    function addControls() {
        for (const actions of document.querySelectorAll('.turn-action-controls')) {
            const scroller = actions.closest(scrollerSelector);
            const menu = actions.querySelector(more) ??
                Array.from(actions.querySelectorAll('button[aria-haspopup="menu"]')).at(-1);
            if (!scroller || !menu || actions.querySelector(control)) continue;

            const button = document.createElement('button');
            button.type = 'button';
            button.setAttribute('data-companion-response-start', '');
            button.setAttribute('aria-label', label);
            button.title = label;
            button.textContent = '↑';
            button.style.cssText = `
                appearance: none; border: 0; background: transparent; color: inherit;
                flex: 0 0 auto; align-self: center; order: 1; margin-left: auto;
                width: 28px; height: 28px; border-radius: 6px;
                font: 18px/1 system-ui; cursor: pointer;
            `;
            button.addEventListener('click', () => {
                const response = actions.parentElement;
                const start = Array.from(response.querySelectorAll('p, pre, ol, ul, table, h1, h2, h3, h4, blockquote'))
                    .find(element => !actions.contains(element) && !element.closest('.sr-only, [aria-hidden="true"]') &&
                        element.getBoundingClientRect().height > 1) ?? response;
                const viewportTop = scroller.getBoundingClientRect().top + scroller.clientTop;
                const header = document.querySelector('#page-header, header.shell-header-controls');
                const headerBottom = header?.getBoundingClientRect().bottom ?? 0;
                const top = scroller.scrollTop + start.getBoundingClientRect().top -
                    Math.max(viewportTop, headerBottom) - 12;
                const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
                scroller.scrollTo({ top, behavior: reduceMotion ? 'instant' : 'smooth' });
            });
            actions.append(button);
        }
    }

    const observer = new MutationObserver(addControls);
    observer.observe(document, { childList: true, subtree: true });
    addControls();
    return () => {
        observer.disconnect();
        document.querySelectorAll(control).forEach(button => button.remove());
    };
}
