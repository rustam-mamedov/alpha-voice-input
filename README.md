# Alpha Voice Input for macOS

[![CI](https://github.com/rustam-mamedov/alpha-voice-input/actions/workflows/ci.yml/badge.svg)](https://github.com/rustam-mamedov/alpha-voice-input/actions/workflows/ci.yml)

Нативная menu bar утилита с двумя способами записи: по умолчанию удерживайте **Fn + Shift** для push-to-talk либо нажмите **Fn + Control** один раз для hands-free записи и ещё раз для завершения. Оба глобальных сочетания можно поменять в Settings. Говорите по-русски, по-английски или смешанно — транскрипция вставится в исходное текстовое поле.

## Готовое приложение

Готовая стабильная копия устанавливается в `/Applications/Alpha Voice Input.app`. Локальный сборочный артефакт создаётся в `dist/Alpha Voice Input.app`.

```bash
open "/Applications/Alpha Voice Input.app"
```

Утилита не показывает Dock icon. Управление и Settings находятся под значком waveform в menu bar.

Пункт **Transcription History…** (`⌥⌘H`, пока открыто menu bar меню) показывает локальную историю диктовок. В окне можно искать, редактировать, копировать и удалять записи. История сохраняется после успешной транскрипции ещё до вставки текста, поэтому результат не потеряется даже при ошибке целевого приложения.

## Первый запуск

При первом открытии Alpha показывает пятишаговый onboarding и сохраняет прогресс между перезапусками:

1. Коротко знакомит с push-to-talk, hands-free и автоматической вставкой.
2. Предлагает вставить и проверить личный OpenAI API key. Ключ хранится только в macOS Keychain.
3. Проводит через три permission:
   - **Microphone** — запись только во время активной диктовки;
   - **Accessibility** — прямая вставка текста и запасной Cmd+V;
   - **Input Monitoring** — глобальное отслеживание выбранных сочетаний.
4. Объясняет push-to-talk, hands-free, Enter и Escape.
5. Даёт выполнить первую настоящую диктовку прямо в тренировочном поле.

После выдачи Accessibility/Input Monitoring macOS может потребовать полностью закрыть и снова открыть приложение. Onboarding продолжится с сохранённого шага. В menu bar всегда доступны **Getting Started…** и **Retry global shortcut**.

Если macOS не показывает приложение в списке permission, нажмите **Request** в Settings, затем **Open Settings**. Локально собранное приложение подписано ad-hoc; не переносите его после выдачи permission, иначе macOS может попросить разрешение заново.

## Использование

1. Поставьте курсор в Telegram, Chrome, Safari, VS Code, Cursor, Slack, Notes или другое текстовое поле.
2. Зажмите push-to-talk сочетание (по умолчанию Fn + Shift). Появится `Listening…` и изменится menu bar icon.
3. Говорите, продолжая удерживать сочетание.
4. Отпустите сочетание. Появятся `Transcribing…`, затем `Inserting…`.

Для длинного текста один раз нажмите и отпустите hands-free сочетание (по умолчанию **Fn + Control**). Руки можно убрать с клавиатуры: запись продолжится, а оверлей покажет hands-free режим. Нажмите **Enter** или выбранное сочетание ещё раз, чтобы закончить и вставить текст. Завершающий Enter перехватывается и не отправляет прежнее содержимое поля; после вставки нажмите Enter ещё раз, если хотите отправить готовый текст.

Во время hands-free записи **быстро нажмите и отпустите Control отдельно**, чтобы переключить текущую запись между **Dictation** и **Prompt input**. Повторный Control переключает обратно; оверлей сразу показывает выбранный режим. При завершении применяется последний выбранный режим. Сохранённый режим в Settings не меняется. Отпускание Fn + Control и сочетания вроде Control+C или Control-click не переключают режим.

Во время hands-free записи нажмите **Escape**, чтобы полностью отменить сессию. Временное аудио удалится, запрос на транскрипцию не отправится, текст не вставится, а приостановленная музыка возобновится. Вне активного hands-free режима Escape не перехватывается.

Floating overlay использует живую waveform-анимацию от реального уровня микрофона, плавные переходы состояний и системный glass material. Settings оформлены как компактный onboarding с визуальным статусом API key и всех permissions.

Если в Settings включено **Pause background media while listening**, активное воспроизведение ставится на паузу перед записью и возобновляется после её завершения. Музыка, которая уже была на паузе, автоматически не запускается.

Утилита запоминает приложение, активное в момент запуска диктовки, и возвращает фокус в него перед вставкой. Для обычных native-полей сначала используется Accessibility `AXSelectedText`; если приложение его не поддерживает, используется Cmd+V. Браузеры всегда получают настоящий foreground Cmd+V, потому что web-редакторы вроде ChatGPT могут принять Accessibility-запись визуально, но не обновить внутреннее DOM/React-состояние. Clipboard сохраняется и восстанавливается, но если пользователь сам изменил clipboard во время короткой вставки, новое содержимое не перезаписывается.

Для terminal apps (включая iTerm2, Terminal, Warp, Ghostty, Kitty и Alacritty), а также встроенных терминалов JetBrains IDE и Android Studio используется terminal-aware paste: приложение ждёт активации сохранённого окна и отправляет Cmd+V напрямую в его process ID. Это совместимо с интерактивными TUI, включая Claude Code; визуальная Accessibility-вставка, которую TUI не видит в своём внутреннем input state, не используется.

### Глобальное сочетание

В Settings → Voice Shortcuts сочетания для push-to-talk и hands-free записываются простым нажатием и применяются сразу, без перезапуска. Можно выбрать F-клавишу, клавишу с модификатором (например, ⌥ + Space) или сочетание минимум из двух модификаторов. Конфликтующие комбинации отклоняются; Enter и Escape зарезервированы для hands-free управления. Кнопка **Restore Defaults** возвращает Fn + Shift и Fn + Control.

События сочетаний только из модификаторов не блокируются, поэтому клавиши не «залипают». Обычная клавиша в пользовательском сочетании перехватывается и не попадает в активное приложение.

## Язык и модель

По умолчанию включён **Auto-detect**. Приложение использует актуальную file transcription модель `gpt-transcribe` через `POST /v1/audio/transcriptions`. В Auto-detect не передаётся фиксированный `language` или `languages[]`, поэтому русский, английский и code-switching остаются исходными, без перевода. Нейтральный prompt отдельно запрещает translation и paraphrasing.

Forced Russian и Forced English доступны только как необязательные language hints. Для смешанной речи оставляйте Auto-detect.

Официальная документация: [File transcription](https://developers.openai.com/api/docs/guides/speech-to-text), [GPT-Transcribe](https://developers.openai.com/api/docs/models/gpt-transcribe).

## Prompt input

В menu bar → **Default input mode → Prompt input** включается режим ввода промптов. Тот же переключатель есть в Settings под Voice Shortcuts. Выбор сохраняется после перезапуска и применяется со следующей записи для обоих сочетаний.

После транскрипции Alpha отправляет только текущий текст в `gpt-4.1-mini` через [Responses API](https://developers.openai.com/api/docs/guides/migrate-to-responses). Модель исправляет вероятные ошибки распознавания, грамматику и формулировки, сохраняя смысл, ограничения, технические термины и исходные языки. Она переписывает промпт, а не отвечает на него. Оверлей показывает **Polishing prompt…**. Экран, clipboard и предыдущая история в запрос не входят; `store: false` отключает сохранение ответа для последующего получения через API.

Дополнительный запрос увеличивает время обработки и оплачивается тем же OpenAI API key. При ошибке, timeout или неполном ответе вставляется исходная транскрипция с уведомлением **Original text inserted**. В Transcription History записи отмечены **Prompt input**; пункт **Original transcription** позволяет посмотреть и скопировать исходный текст. История остаётся локальной, включая оригинал. Для обычного ввода выберите **Default input mode → Dictation**.

## Dictation cleanup

В Settings называется **Dictation cleanup**, по умолчанию выключен и применяется только в Dictation. В Prompt input используется отдельный шаг переписывания. При включении prompt разрешает только осторожную пунктуацию, пробелы и регистр, продолжая запрещать перевод, перефразирование и удаление технических терминов.

## Usage Insights

Пункт **Usage Insights…** в menu bar показывает локальную продуктовую аналитику: успешность диктовок, активные дни, длительность записи, end-to-end latency, hands-free share, приложения назначения, причины ошибок и примерную экономию времени.

Аналитика не сохраняет текст диктовок, аудио, API key, clipboard или имена файлов и ничего не отправляет автоматически. Её можно отключить, удалить или экспортировать как privacy-safe JSON. Кнопка **Copy report for Codex** создаёт агрегированный Markdown-отчёт для продуктового анализа.

## Тишина, privacy и ошибки

- Записи короче 0.35 секунды или с пиковым уровнем не выше −42 dB не отправляются.
- Запись ведётся только во время активной push-to-talk или hands-free диктовки.
- Временный `.m4a` удаляется после успеха, ошибки или отмены.
- Текст успешных транскрипций, время, длительность и имя целевого приложения сохраняются локально в `~/Library/Application Support/Alpha Voice Input/transcriptions.json`. Аудиозаписи в историю не попадают. История из прежнего каталога OpenAI Voice Input автоматически копируется при первом запуске новой версии.
- API key не логируется и хранится в Keychain.
- Обработаны network timeout/offline, 401/403, 413, 429, пустой ответ, denied permissions и недоступный target app.

## Проверочные фразы

- Русский: `Привет, как дела сегодня?`
- English: `Please update the component and add a fallback.`
- Mixed RU/EN: `Добавь новый endpoint в trading service и сделай retry через RabbitMQ.`
- Mixed EN/RU: `Please update этот компонент and add a fallback для API request.`

## Сборка и тесты

Требования: macOS 14+, полный Xcode и XcodeGen.

```bash
brew install xcodegen
cd OpenAIVoiceInput
./scripts/build.sh
```

Unit tests:

```bash
xcodebuild \
  -project OpenAIVoiceInput.xcodeproj \
  -scheme OpenAIVoiceInput \
  -configuration Debug \
  -derivedDataPath build/TestDerivedData \
  CODE_SIGN_IDENTITY=- \
  test
```

Создать готовый ZIP для передачи:

```bash
./scripts/package-release.sh
```

## Git workflow и CI/CD

- `main` — стабильная ветка; изменения вносятся через короткие feature/fix-ветки и pull request.
- GitHub Actions запускает полный набор unit-тестов и собирает universal macOS ZIP для каждого push в `main` и ручного запуска.
- Последний CI-билд доступен в **Actions → CI → Artifacts**.
- Тег вида `v1.0.0` создаёт GitHub Release с ZIP и SHA-256 checksum. Версия тега должна совпадать с `MARKETING_VERSION` в `project.yml`.
- `build/`, `dist/`, пользовательские настройки Xcode, сертификаты и секреты не коммитятся.

Подробности: [CONTRIBUTING.md](CONTRIBUTING.md).
