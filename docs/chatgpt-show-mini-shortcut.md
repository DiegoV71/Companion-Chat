# Как освободить сочетание Show Mini

Эта инструкция нужна, если настольный ChatGPT уже использует сочетание, которое вы хотите назначить Companion Chat. Можно сразу выбрать другое сочетание в **Companion Chat → Настройки → Сочетания клавиш**. Настольный ChatGPT и утилита для Show Mini для этого не требуются.

В настольном ChatGPT открой «Настройки → Сочетания клавиш», найди **Show Mini** или **Show pet** и назначь другое сочетание. Если версия приложения предлагает очистить привязку, можно удалить её там же. [Справка OpenAI](https://learn.chatgpt.com/docs/pets#show-or-hide-the-floating-controls)

Если пункт недоступен, используй отдельную утилиту. Она работает с массивом привязок в файле `~/.codex/keybindings.json` или `$CODEX_HOME/keybindings.json`. `openAvatarOverlay` — недокументированный идентификатор команды, который может измениться при обновлении ChatGPT. [Проверенный формат в Quick Chat v0.4.0](https://github.com/shuaibird/Quick-Chat/blob/v0.4.0/Sources/QuickChat/Core/Keymap/KeymapOverride.swift)

1. Из корня репозитория проверь состояние командой `python3 scripts/chatgpt-show-mini-shortcut.py status`.
2. Полностью заверши настольный ChatGPT через `⌘Q`, выполни `python3 scripts/chatgpt-show-mini-shortcut.py disable` и открой ChatGPT снова.
3. Чтобы вернуть прежнюю привязку, снова заверши ChatGPT, выполни `python3 scripts/chatgpt-show-mini-shortcut.py restore` и открой ChatGPT.

При отключении сохраняются только прежние записи Show Mini или факт их отсутствия. Восстановление сохраняет остальные привязки и останавливается, если привязку Show Mini успели изменить. Companion Chat запускается независимо от этой утилиты. Применение изменений и перезапуск настольного ChatGPT выполняются вручную.

Если Companion Chat уже сообщил о конфликте, после освобождения клавиш назначь сочетание заново в разделе «Сочетания клавиш».
