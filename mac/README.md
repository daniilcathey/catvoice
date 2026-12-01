# CatVoice для Mac

Живые голоса CatChat на Mac: 17 голосов «CatVoice …» появляются в списке голосов macOS рядом с Milena, и WoW читает ими чат и неозвученные квесты.

Нужно: Mac на Apple Silicon (M1 и новее), macOS 13 Ventura или новее, ~3 ГБ места на время установки. Пароль и платные подписи не нужны.

## Установка

Закройте WoW, откройте «Терминал» и вставьте одну строку:

```
cd "$TMPDIR" && rm -rf catvoice CatVoice-Mac-*.tar.gz && curl -LO https://github.com/daniilcathey/catvoice/releases/latest/download/CatVoice-Mac-0.2.0.tar.gz && tar xzf CatVoice-Mac-0.2.0.tar.gz && bash catvoice/mac/install.sh
```

В конце должно быть «ПРОВЕРКА: ок». Потом в игре: `/catchat test`.

Обновление — та же строка. Снять: `bash ~/.local/share/catvoice/mac/uninstall.sh`.

## Как устроено

- `CatVoice.app` в «Программах» несёт голосовое расширение macOS (Speech Synthesis Provider). Подпись бесплатная (ad-hoc), поэтому ставится командой в Терминале, а не из App Store.
- Расширение передаёт текст синтезатору CatVoice через файлы в `~/.local/state/catvoice/mac` (права сети у голосового расширения macOS не даёт показывать его голоса).
- Синтезатор — тот же, что на Linux (Python 3.12, torch, модель), в `~/.local/share/catvoice`; работает в фоне как агент пользователя `com.catvoice.server` и стартует при входе в систему.
- Проверка без игры: `bash ~/.local/share/catvoice/mac/check.sh`. Журнал: `~/.local/state/catvoice/logs/agent.log`.

Для разработки: `app/build.sh` (Xcode, xcodegen) и `app/package.sh` собирают пакет; проверка на чистой macOS — `.github/workflows/mac-install.yml`.
