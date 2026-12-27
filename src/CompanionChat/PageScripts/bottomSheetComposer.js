() => {
    const layout = 'data-companion-bottom-sheet-layout';
    const surface = 'data-companion-bottom-sheet-surface';
    const editorSelector = '.ProseMirror[contenteditable="true"], #prompt-textarea[contenteditable="true"]';
    const composerControl = '#composer-submit-button, [data-testid="send-button"], [data-testid="composer-plus-btn"], [data-testid="composer-speech-button"], button[aria-label="Add files and more"]';
    const style = document.createElement('style');
    style.textContent = `
        [${layout}] {
            margin-inline: 0 !important;
            margin-block-end: 0 !important;
            padding-inline: 0 !important;
            padding-block-end: 0 !important;
            max-inline-size: none !important;
            inline-size: 100% !important;
            box-sizing: border-box !important;
        }
        [${surface}] {
            border-bottom-left-radius: 0 !important;
            border-bottom-right-radius: 0 !important;
            padding-bottom: 4px !important;
        }
        :has(> .thread-composer-column[${layout}]) {
            --thread-composer-bottom-inset: 0px !important;
        }
        [data-companion-chat-transcript] [${surface}] {
            /* The overlay scrollbar's track occupies the rightmost 10 pixels. */
            padding-right: 10px !important;
        }
    `;
    document.head.append(style);

    const markers = new Map([[layout, new Set()], [surface, new Set()]]);
    function update() {
        const layoutNodes = new Set();
        const surfaces = new Set();
        for (const editor of document.querySelectorAll(editorSelector)) {
            const form = editor.closest('form');
            if (!form?.querySelector(composerControl)) continue;
            const footer = form.closest('#thread-bottom-container') ??
                form.closest('.thread-composer-column') ??
                form.closest('[data-streamed-home-composer]');
            if (!footer) continue;
            layoutNodes.add(form);
            for (let node = form.parentElement; node; node = node.parentElement) {
                layoutNodes.add(node);
                if (node === footer) break;
            }

            // The rounded surface wraps both the editor and the composer controls.
            for (let node = editor.parentElement; node && form.contains(node); node = node.parentElement) {
                if (!node.querySelector(composerControl)) continue;
                const computed = getComputedStyle(node);
                if (!parseFloat(computed.borderTopLeftRadius) && !parseFloat(computed.borderTopRightRadius)) continue;
                surfaces.add(node);
                break;
            }
        }
        for (const [marker, next] of [[layout, layoutNodes], [surface, surfaces]]) {
            const previous = markers.get(marker);
            for (const node of previous) if (!next.has(node)) node.removeAttribute(marker);
            for (const node of next) if (!previous.has(node)) node.setAttribute(marker, '');
            markers.set(marker, next);
        }
    }

    function containsEditor(node) {
        return node instanceof Element && (node.matches(editorSelector) || node.querySelector(editorSelector));
    }

    const observer = new MutationObserver(records => {
        for (const { target, addedNodes, removedNodes } of records) {
            // React may replace the entire form, or only its controls. Ignore streamed replies.
            if (target.closest('form') || Array.from(addedNodes).some(containsEditor) ||
                Array.from(removedNodes).some(containsEditor)) {
                update();
                return;
            }
        }
    });
    observer.observe(document.body, { childList: true, subtree: true });
    update();
    return () => {
        observer.disconnect();
        style.remove();
        for (const [marker, nodes] of markers) for (const node of nodes) node.removeAttribute(marker);
    };
}
