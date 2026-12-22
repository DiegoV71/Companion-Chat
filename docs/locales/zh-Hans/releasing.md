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

在 CI 中，GitVersion 根据 Git 历史和标签计算版本。GitHub Actions 使用工作流运行编号作为构建编号。推送匹配的 `vX.Y.Z` 标签，或在 `main` 上运行 **Build Companion Chat**，启用 `publish_release` 并将 `release_tag` 留空。工作流上传四个构建产物和已签名的 `appcast.xml` 后会发布稳定版本。应用从最新稳定版本读取此文件。CI 会在 GitHub 自动生成的发行说明中补充自上一个稳定版本标签以来的提交列表。

向 `main` 推送、发起拉取请求或在未启用 `publish_release` 的情况下手动运行时，四个文件会保存为 GitHub Actions 构建产物。手动构建可选择 `macos-26-intel`（默认）或 `macos-26`。若要构建已有标签所指向的提交，请在 `release_tag` 中输入该标签。

## 签名和验证更新

使用 Sparkle 2.11 的 `generate_keys` 生成 EdDSA 密钥对，然后使用 `generate_keys -x <private-key-file>` 将私钥导出到受保护的文件。将公钥保存到 GitHub Actions 仓库变量 `SPARKLE_PUBLIC_ED_KEY`，并将导出的 Base64 文本保存到仓库机密 `SPARKLE_PRIVATE_ED_KEY`。后续版本需使用同一密钥对，并妥善备份。[Sparkle 文档](https://sparkle-project.org/documentation/)

如需在本地打包中启用更新，请在运行 `scripts/package-release.sh` 时设置 `SPARKLE_PUBLIC_ED_KEY` 和 `SPARKLE_PRIVATE_ED_KEY`。没有公钥的构建会关闭更新功能。应用采用临时签名（ad hoc），Sparkle 更新另用 EdDSA 密钥签名。PKG 没有 Developer ID 签名，构建产物也未经 Apple 公证。

如果当前版本没有更新功能，请手动安装首个包含 Sparkle 的版本。在较旧的 Sparkle 版本中打开 **设置 → 关于 → 更新**，点击 **检查更新…**。也可以在此处启用或关闭自动检查和自动安装。验证后台下载的更新能在退出时安装，并确认重新打开应用后设置和 ChatGPT 会话得以保留。
