enum ChatScrollbarStyle {
    static let script = """
    (() => {
        if (location.origin !== 'https://chatgpt.com' && location.origin !== 'https://www.chatgpt.com') return;

        const css = `
            :where(html, body, *) {
                overscroll-behavior-x: none !important;
            }

            @layer companion-chat-scrollbars {
                @media (prefers-color-scheme: dark) {
                    :root { --companion-chat-scrollbar-surface: #000; }
                }

                @media not (prefers-contrast: more) {
                    @supports (scrollbar-color: red transparent) {
                        /* Native thin scrollbars ignore the WebKit scrollbar pseudo-elements. */
                        :where(*) {
                            scrollbar-color: color-mix(in srgb, currentColor 38%, transparent) transparent !important;
                            scrollbar-gutter: auto !important;
                        }

                    }

                    @supports not (scrollbar-color: red transparent) {
                        :where(*)::-webkit-scrollbar {
                            width: 8px;
                            height: 8px;
                        }

                        :where(*)::-webkit-scrollbar,
                        :where(*)::-webkit-scrollbar-track,
                        :where(*)::-webkit-scrollbar-track-piece,
                        :where(*)::-webkit-scrollbar-corner {
                            background: var(--companion-chat-scrollbar-surface, Canvas) !important;
                            border: 0 !important;
                            outline: 0 !important;
                            box-shadow: none !important;
                        }

                        :where(*)::-webkit-scrollbar-thumb {
                            background-color: rgb(127 127 127 / 62%);
                            background-color: color-mix(in srgb, currentColor 34%, transparent);
                            background-clip: padding-box;
                            border: 2px solid transparent;
                            border-radius: 6px;
                        }

                        :where(*)::-webkit-scrollbar-thumb:hover {
                            background-color: rgb(127 127 127 / 80%);
                            background-color: color-mix(in srgb, currentColor 50%, transparent);
                        }
                    }

                    [data-companion-chat-transcript]::-webkit-scrollbar {
                        display: none !important;
                    }
                }
            }
        `;

        if ('adoptedStyleSheets' in document && typeof CSSStyleSheet.prototype.replaceSync === 'function') {
            const sheet = new CSSStyleSheet();
            sheet.replaceSync(css);
            document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
            return;
        }

        function installStyle() {
            const style = document.createElement('style');
            style.textContent = css;
            document.head?.append(style);
        }

        if (document.head) {
            installStyle();
        } else {
            document.addEventListener('DOMContentLoaded', installStyle, { once: true });
        }
    })();
    """
}
