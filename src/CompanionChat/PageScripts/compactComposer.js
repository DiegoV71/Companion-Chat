() => {
    const style = document.createElement('style');
    const composer = `:is(
        .thread-composer-column form,
        form:has(button[data-testid="composer-plus-btn"], button[aria-label="Add files and more"])
    ):not(:has(button[aria-pressed="true"]))`;
    const editor = '.ProseMirror[contenteditable="true"]';
    style.textContent = `
        ${composer} :has(> * > ${editor}) {
            padding-block: 8px 4px !important;
        }
        ${composer} :has(> ${editor}) {
            min-block-size: 0 !important;
            max-block-size: 3lh !important;
            margin-block-end: 0 !important;
            overflow-y: auto !important;
        }
        ${composer} ${editor} {
            min-block-size: 1lh !important;
        }
    `;
    document.head.append(style);
    return () => style.remove();
}
