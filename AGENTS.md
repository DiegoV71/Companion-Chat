# Companion Chat

- Планы и пользовательские пояснения составляй на русском языке.
- Перед изменениями, зависящими от SDK, фреймворка или CLI, сверяй документацию через Context7.
- При независимых задачах используй субагентов и назначай им разные файлы.
- Целевое поведение описано в `openspec/specs/companion-chat/spec.md`.
- Companion Chat — самостоятельное приложение macOS. Встраивай настоящий `chatgpt.com` через системный WebKit. Храни веб-сеанс в штатном хранилище WebKit приложения.
- Пользователь входит через интерфейс ChatGPT. Работа приложения не зависит от сторонних браузеров, их расширений или настольного ChatGPT.
- Собирай приложение командой `scripts/build-app.sh`. Проверяй OpenSpec командой `OPENSPEC_TELEMETRY=0 pnpm dlx @fission-ai/openspec@2.4.1 validate companion-chat --type spec --strict --no-interactive`.
