<img src="../../../packaging/Brand/companion-chat-icon.svg" width="104" alt="">

# Companion Chat

**ChatGPT Classic 的随身聊天窗口回来了**

[English](../../../README.md) · [Русский](../ru/README.md) · [Deutsch](../de/README.md) · [Français](../fr/README.md) · **简体中文**

在 Mac 上使用任何应用时，按下 `⌥Space` 就能打开 ChatGPT 并直接输入。聊天面板会浮在当前工作窗口上方。面板处于活动状态时，再按一次即可隐藏面板，并将焦点交还给之前的应用。

<img src="../../media/chat-window-dark.png" width="400" alt="Companion Chat 深色外观下的 ChatGPT 悬浮窗口。">

## 快速开始

打开 Companion Chat，在面板中登录你的账号。登录后，可以用快捷键打开聊天，也可以点击 macOS 菜单栏中的 Companion Chat 图标。

| 默认快捷键 | 操作 |
| --- | --- |
| `⌥Space` | 打开 ChatGPT |
| `⌥⇧Space` | 打开网页版 Codex |

ChatGPT 和 Codex 各自保留已打开的页面，并共用同一个登录会话。你可以在设置中更改快捷键。

## 功能

- 面板可以在指定显示器或鼠标指针所在的显示器上打开。你可以设置窗口大小和位置，也可以让应用记住手动调整后的大小和位置。
- 控制栏位置、窗口出现时的动画效果和隐藏时的动画时长可单独设置。外观可以跟随系统，也可以选择浅色或深色。
- 界面支持俄语、英语、德语、法语和简体中文。选择「系统语言」后，应用会根据 macOS 的语言设置选用支持的语言。

<img src="../../media/settings-window-dark-zh-Hans.png" width="680" alt="Companion Chat 深色外观下的「窗口」设置，包括摆放、大小、窗口动画和聊天。">

## 安装与构建

需要 macOS 13 或更高版本。通用版本同时支持 Apple 芯片和 Intel 芯片的 Mac。

在 [Releases](https://github.com/DiegoV71/Companion-Chat/releases) 中选择 ZIP、PKG 或 DMG。解压 ZIP 或打开 DMG，然后将 `Companion Chat.app` 移到「应用程序」文件夹。使用 PKG 会将应用安装到 `/Applications`。

从源代码构建需要安装 Xcode 或 Command Line Tools，且 Swift 版本须为 5.9 或更高。请在仓库根目录运行以下命令。

```bash
./scripts/build-app.sh
open ".build/Companion Chat.app"
```

[构建通用压缩包并准备发布](releasing.md)

## 登录方式

Companion Chat 使用系统自带的 WebKit 打开 `chatgpt.com`。你可以直接在 ChatGPT 页面上登录，登录会话保存在应用的 WebKit 持久化存储中。日常使用只需要 Companion Chat 和一个 ChatGPT 账号。如果已安装 ChatGPT 桌面应用，也可以在其中打开当前对话。

可用功能和登录方式取决于 ChatGPT 和你选择的登录服务提供商。仅使用通行密钥登录的情况尚未验证。

Companion Chat 是 Pavel Kuznetsov 的独立项目。ChatGPT 和 Codex 是 OpenAI 的产品。

[行为规范](../../../openspec/specs/companion-chat/spec.md)
