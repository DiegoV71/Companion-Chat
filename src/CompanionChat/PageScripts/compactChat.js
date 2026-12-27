() => {
    const style = document.createElement('style');
    style.textContent = `.thread-scroll-container .relative.flex.shrink-0:has(> .flex.min-h-full.flex-1.pb-5 .turn-action-controls) {
    padding-block-end: 8px !important;
}
.thread-scroll-container .relative.flex.shrink-0 > .flex.min-h-full.flex-1.pb-5:has(.turn-action-controls) {
    padding-block-end: 0 !important;
}
div.text-center.text-xs.text-pretty.text-secondary.select-none.min-h-6.pt-2,
.thread-scroll-container div.mt-3.flex.justify-center.select-none:has(
    > aside[aria-label].inline-flex.max-w-full.rounded-xl.border.border-default.text-secondary button[aria-pressed][aria-label]
) {
    display: none !important;
}`;
    document.head.append(style);
    return () => style.remove();
}
