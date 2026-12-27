() => {
    const closeButton = 'button[data-testid="close-sidebar-button"], button[aria-label="Hide sidebar" i]';
    const style = document.createElement('style');
    style.textContent = `
        #stage-slideover-sidebar,
        #stage-sidebar-tiny-bar,
        button[data-testid="open-sidebar-button"],
        button[aria-label="Show sidebar" i] {
            display: none !important;
        }
    `;

    // Close a drawer through the page so it releases the modal focus and
    // restores interaction with the chat.
    function closeSidebar() {
        document.querySelector(closeButton)?.click();
    }

    const observer = new MutationObserver(closeSidebar);
    closeSidebar();
    document.head.append(style);
    observer.observe(document.body, {
        childList: true, subtree: true, attributes: true,
        attributeFilter: ['aria-expanded', 'data-state']
    });
    return () => {
        observer.disconnect();
        style.remove();
    };
}
