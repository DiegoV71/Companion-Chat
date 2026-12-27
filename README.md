<img src="packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**The ChatGPT Classic companion chat is back**

**English** · [Русский](docs/locales/ru/README.md) · [Deutsch](docs/locales/de/README.md) · [Français](docs/locales/fr/README.md) · [简体中文](docs/locales/zh-Hans/README.md)

> This branch documents the upcoming 1.2.0 release. The live [Releases page](https://github.com/DiegoV71/Companion-Chat/releases) lists the versions available to download.
>
> [Draft release notes](docs/release-notes/1.2.0.md) (Russian)

Press `⌥Space` from any app on your Mac to bring up ChatGPT and start typing. The panel floats above your work. Press the shortcut again while the panel is active to hide it and return focus to your previous app.

<img src="docs/media/chat-window-dark.png" width="400" alt="Companion Chat’s floating ChatGPT window in Dark appearance.">

## Quick start

Open Companion Chat and sign in from the panel. Then open the chat with your shortcut or from the Companion Chat icon in the macOS menu bar.

| Default shortcut | Action |
| --- | --- |
| `⌥Space` | Open ChatGPT |
| `⌥⇧Space` | Open Codex on the web |
| `⌃⇧D` | Start dictation in the focused ChatGPT panel |

ChatGPT and Codex keep separate open pages and share a sign-in session. You can change the global shortcuts in Settings. For dictation, use the physical `D` key with Control and Shift in any keyboard layout. At the first microphone request, grant access for ChatGPT and approve the macOS permission if prompted. **Settings → General → Microphone** lets you enable echo cancellation for dictation. It is off by default and can delay the start of recording when enabled.

To insert selected text when opening ChatGPT, click **Grant Permission…** in **Companion Chat Settings → General**. Companion Chat requests access and opens macOS System Settings. On macOS 27.3 or later, click **+** and choose **Recently Requested → Companion Chat**, then grant access. Back in Companion Chat, enable **Insert selection when opening chat**. It is off by default.

Select text in a supported app and press `⌥Space` to insert plain text with the original line breaks. The text is appended on a new line if you already have a draft. Edit and send the message when ready. If you have several ChatGPT panels, the text goes into the one you used last.

Companion Chat reads text, including selections in read-only content, when the source app exposes the selection through macOS Accessibility. The opening shortcut leaves the system clipboard untouched. If the source app does not expose the selection, the chat opens with its current input intact.

## Features

- Open the panel on a selected display or on the display with your pointer. Set its size and position, and save manual changes.
- Open additional chat panels and snap a panel to a corner, the center of the display, or a neighboring panel. A preview marks the snap position. Hold `⌥` while dragging to position the panel freely.
- Right-click **New Instance** to open a temporary ChatGPT conversation in a new window with a glass effect and 80% content opacity.
- A visible chat follows a streaming answer when you are already at the bottom, even while you work in another app. Scroll up to pause following and return to the bottom to resume.
- When Companion Chat detects ChatGPT’s image viewer, it enlarges the current chat window and centers it on the screen. Closing the viewer restores the window’s previous size and position.
- Choose where the button bar sits and adjust the window animation. Match macOS appearance or choose Light or Dark.
- Use the interface in Russian, English, German, French, or Simplified Chinese. System Language picks a supported language from your macOS preferences.

<img src="docs/media/settings-window-dark-en.png" width="680" alt="Window settings for placement, size, animation, and chat in Dark appearance.">

## Custom page scripts

Under **Settings → Page Scripts**, built-in scripts can compact the composer and chat, add a shortcut to the beginning of an answer, or hide the ChatGPT sidebar. The built-in **Edge-to-Edge Composer** script is on by default. It extends the composer to the sides and bottom of the window on the start page and in chats.

For a custom script, choose **Add Script…**, select a trusted `.js` file, then turn it on. Custom scripts are off by default. Use the **…** menu to open the scripts folder or refresh the list after editing files manually.

Scripts run as JavaScript with access to the main ChatGPT page’s DOM. Page globals and the app’s native message handlers are in separate contexts.

```js
const style = document.createElement('style');
style.textContent = 'a { text-underline-offset: 3px; }';
document.head.append(style);
api.onCleanup(() => style.remove());
```

`api.onCleanup(callback)` registers an action to run when the script is disabled. Reload the page to undo changes from a script without cleanup. To apply edits to an enabled file, reload the page or toggle the script if it has cleanup.

[Page script API and examples](docs/page-scripts.md)

## Install or build

Requires macOS 13 or later. The universal build runs on Apple silicon and Intel Macs.

In [Releases](https://github.com/DiegoV71/Companion-Chat/releases), choose the ZIP, PKG, or DMG. Unzip the ZIP or open the DMG, then move `Companion Chat.app` to Applications. The PKG installs the app to `/Applications`.

To build from source, use Xcode or Command Line Tools with Swift 5.9 or later. Run these commands from the repository root.

```bash
./scripts/build-app.sh
open ".build/Companion Chat.app"
```

To keep macOS Accessibility permission across local builds, use the same signing certificate from your Keychain each time. Store its name or fingerprint with `git config --local companionChat.devSigningIdentity "<identity>"`, or override that setting with `COMPANION_CHAT_DEV_SIGNING_IDENTITY` for a build.

[Build and release instructions](docs/releasing.md)

## How sign-in works

Companion Chat opens `chatgpt.com` in macOS WebKit. You sign in on the ChatGPT page, and the app keeps your session in persistent WebKit storage. You can use Companion Chat with your ChatGPT account. The command to open a conversation in desktop ChatGPT uses that app when it is installed.

Feature and sign-in availability depends on ChatGPT and your identity provider. Signing in with a passkey as the only option has yet to be verified.

Companion Chat is an independent project by Pavel Kuznetsov. ChatGPT and Codex are OpenAI products.

[Behavior specification](openspec/specs/companion-chat/spec.md)
