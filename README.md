<img src="packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**The ChatGPT Classic companion chat is back**

**English** · [Русский](docs/locales/ru/README.md) · [Deutsch](docs/locales/de/README.md) · [Français](docs/locales/fr/README.md) · [简体中文](docs/locales/zh-Hans/README.md)

Press `⌥Space` from any app on your Mac to bring up ChatGPT and start typing. The panel floats above your work. Press the shortcut again while the panel is active to hide it and return focus to your previous app.

<img src="docs/media/chat-window-dark.png" width="400" alt="Companion Chat’s floating ChatGPT window in Dark appearance.">

## Quick start

Open Companion Chat and sign in from the panel. Then open the chat with your shortcut or from the Companion Chat icon in the macOS menu bar.

| Default shortcut | Action |
| --- | --- |
| `⌥Space` | Open ChatGPT |
| `⌥⇧Space` | Open Codex on the web |

ChatGPT and Codex keep separate open pages and share a sign-in session. You can change both shortcuts in Settings.

## Features

- Open the panel on a selected display or on the display with your pointer. Set its size and position, and save manual changes.
- Choose where the button bar sits and adjust the window animation. Match macOS appearance or choose Light or Dark.
- Use the interface in Russian, English, German, French, or Simplified Chinese. System Language picks a supported language from your macOS preferences.

<img src="docs/media/settings-window-dark-en.png" width="680" alt="Window settings for placement, size, animation, and chat in Dark appearance.">

## Install or build

Requires macOS 13 or later. The universal build runs on Apple silicon and Intel Macs.

In [Releases](https://github.com/DiegoV71/Companion-Chat/releases), choose the ZIP, PKG, or DMG. Unzip the ZIP or open the DMG, then move `Companion Chat.app` to Applications. The PKG installs the app to `/Applications`.

To build from source, use Xcode or Command Line Tools with Swift 5.9 or later. Run these commands from the repository root.

```bash
./scripts/build-app.sh
open ".build/Companion Chat.app"
```

[Build and release instructions](docs/releasing.md)

## How sign-in works

Companion Chat opens `chatgpt.com` in macOS WebKit. You sign in on the ChatGPT page, and the app keeps your session in persistent WebKit storage. You can use Companion Chat with your ChatGPT account. The command to open a conversation in desktop ChatGPT uses that app when it is installed.

Feature and sign-in availability depends on ChatGPT and your identity provider. Signing in with a passkey as the only option has yet to be verified.

Companion Chat is an independent project by Pavel Kuznetsov. ChatGPT and Codex are OpenAI products.

[Behavior specification](openspec/specs/companion-chat/spec.md)
