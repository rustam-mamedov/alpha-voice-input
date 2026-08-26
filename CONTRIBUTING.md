# Contributing

## Рабочий процесс

1. Обновите `main` и создайте ветку `feat/<short-name>`, `fix/<short-name>` или `chore/<short-name>`.
2. Делайте небольшие осмысленные коммиты в imperative mood.
3. Перед push выполните тесты и release-сборку.
4. Откройте pull request, дождитесь зелёного CI и выполните squash merge.
5. Удалите ветку после merge.

```bash
xcodegen generate
xcodebuild \
  -project OpenAIVoiceInput.xcodeproj \
  -scheme OpenAIVoiceInput \
  -configuration Debug \
  -destination "platform=macOS" \
  -derivedDataPath build/TestDerivedData \
  CODE_SIGNING_ALLOWED=NO \
  test

./scripts/package-release.sh
```

## Релиз

1. Обновите `MARKETING_VERSION` и `CURRENT_PROJECT_VERSION` в `project.yml`.
2. Выполните тесты и объедините release PR в `main`.
3. Создайте и отправьте matching tag, например `v1.1.0`.
4. Workflow `Release` создаст GitHub Release и приложит universal ZIP и SHA-256 checksum.

## Privacy checklist

- Никогда не коммитьте OpenAI API keys, сертификаты, provisioning profiles, аудиозаписи или локальные файлы Application Support.
- Новая аналитика должна оставаться локальной и не содержать текст диктовок, аудио, clipboard или имена файлов.
- Изменения записи, глобальных hotkeys, Accessibility и вставки текста должны сопровождаться regression-тестами.
