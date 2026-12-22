# Подготовка релиза Companion Chat

**Русский** · [English](locales/en/releasing.md) · [Deutsch](locales/de/releasing.md) · [Français](locales/fr/releasing.md) · [简体中文](locales/zh-Hans/releasing.md)

## Собрать и проверить

Команды выполняются из корня репозитория на macOS.

```bash
./scripts/build-app.sh
OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive
./scripts/package-release.sh
```

Скрипт проверяет архитектуры `arm64` и `x86_64`, подписывает приложение ad hoc и сохраняет четыре артефакта в `.build/release/`. Номер версии берётся из `CFBundleShortVersionString` в [Info.plist](../packaging/Info.plist).

- `.zip` содержит универсальное приложение. Файл `.zip.sha` хранит его контрольную сумму SHA-256.
- `.pkg` устанавливает приложение в `/Applications`. В `.dmg` есть приложение и ярлык папки «Программы» для установки перетаскиванием.

Проверьте контрольную сумму из каталога артефактов. Пример для версии 1.0.0.

```bash
cd .build/release
shasum -a 256 -c Companion-Chat-1.0.0-macos-universal.zip.sha
```

В собранном приложении проверьте оба глобальных сочетания, смену темы и языка в «Основных», запись и конфликт сочетаний. Для проверки входа используйте тестовый аккаунт, а для публичных снимков — тестовые данные.

## Черновик релиза на GitHub

На pull request и при ручном запуске workflow собирает все четыре файла и сохраняет их в артефакте GitHub Actions. Отправка тега версии, например `v1.0.0`, также создаёт или обновляет черновик релиза. Тег должен соответствовать версии в `Info.plist`.

Проверьте черновик и список изменений перед открытием релиза. Приложение использует подпись ad hoc, установщик PKG без подписи Developer ID. Артефакты не нотариализированы.
