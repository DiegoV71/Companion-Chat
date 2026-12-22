# 准备发布 Companion Chat

[English](../../releasing.md) · [Русский](../ru/releasing.md) · [Deutsch](../de/releasing.md) · [Français](../fr/releasing.md) · **简体中文**

## 构建与验证

请在 macOS 上的仓库根目录运行以下命令。

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

`scripts/package-release.sh` 会验证 `arm64` 和 `x86_64` 两种架构，对应用进行临时签名（ad hoc），并将四个构建产物保存到 `.build/release/`。版本号取自 [Info.plist](../../../packaging/Info.plist) 中的 `CFBundleShortVersionString`。

- `.zip` 包含通用版应用。`.zip.sha` 中记录了 ZIP 的 SHA-256 校验和。
- `.pkg` 将应用安装到 `/Applications`。`.dmg` 包含应用和「应用程序」文件夹的快捷方式，可拖放安装。

在构建产物目录中验证校验和。以下以 1.0.0 版本为例。

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

运行构建好的应用，检查两组全局快捷键，验证「常规」中的外观和语言切换，并测试快捷键录制和冲突处理。请用测试账号验证登录，公开材料中的截图也应使用测试数据。

## 在 GitHub 上发布版本

在 CI 中，GitVersion 根据完整的 Git 历史和标签计算版本。工作流在构建前将版本写入 `Info.plist`。本地打包时使用 `Info.plist` 中已有的版本。

要发布版本，请在 `main` 分支上运行 **Build Companion Chat**，并启用 `publish_release`。验证四个文件后，工作流会为本次构建的提交创建 `vX.Y.Z` 标签，并发布版本及这些文件。推送有效的稳定版本标签也会发布版本。CI 会在 GitHub 自动生成的发行说明中补充自上一个稳定版本标签以来的提交列表。

向 `main` 推送、发起拉取请求，或在关闭 `publish_release` 的情况下手动运行时，文件仅保存为 GitHub Actions 构建产物。手动构建可选择 `macos-26-intel`（默认）或 `macos-26`。若要构建已有标签所指向的提交，请在 `release_tag` 中输入该标签，例如 `v1.0.0`。

应用采用临时签名（ad hoc）。PKG 没有 Developer ID 签名，构建产物也未经 Apple 公证。
