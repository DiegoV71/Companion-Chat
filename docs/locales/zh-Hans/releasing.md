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

## 在 GitHub 上准备发布草稿

向 `main` 推送、发起拉取请求或手动运行工作流时，GitHub Actions 会构建并保存这四个文件。推送版本标签（例如 `v1.0.0`）后，工作流还会创建或更新发布草稿。标签版本必须与 `Info.plist` 一致。

手动运行时请选择 `main` 分支。默认运行器为 `macos-26-intel`，手动运行时也可以选择 `macos-26`。可在 `release_tag` 中填入已有标签，例如 `v1.0.0`，以构建该标签所指向的提交。

公开发布前，请核对草稿和版本说明。应用采用临时签名（ad hoc）。PKG 没有 Developer ID 签名，构建产物也未经 Apple 公证。
