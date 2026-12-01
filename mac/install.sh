#!/bin/bash
# CatVoice для macOS — живые голоса CatChat как голоса системы (WoW видит их в списке голосов, как Milena).
#
#   bash install.sh        поставить или обновить (повторный запуск ничего не ломает)
#   bash uninstall.sh      снять (лежит и в ~/.local/share/catvoice/mac/)
#
# Как устроено: CatVoice.app в «Программах» несёт голосовое расширение macOS. Расширение передаёт текст синтезатору
# CatVoice (тот же, что на Linux: Python 3.12 + torch, модель) через файлы в ~/.local/state/catvoice/mac, синтезатор
# работает в фоне как агент пользователя (launchd). Платной подписи Apple нет — подпись бесплатная (ad-hoc); поэтому
# ставим командой в Терминале. Ничего не ставит в систему и не просит пароль: всё в папке пользователя.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"                       # распакованный пакет: server/ voices/ model/ mac/
APP="${CATVOICE_HOME:-$HOME/.local/share/catvoice}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/catvoice"
LABEL=com.catvoice.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"
# Python 3.12 без прав администратора и без инструментов Xcode: сборка python-build-standalone (Astral), версия
# закреплена, архив сверяется по SHA-256 (из SHA256SUMS выпуска 20261124).
PY_VER="3.12.16+20261124"
PY_URL="https://github.com/astral-sh/python-build-standalone/releases/download/20261124/cpython-3.12.16%2B20261124-aarch64-apple-darwin-install_only.tar.gz"
PY_SHA="431b99a9c2cdd37ad9b06e425be0e520d2dbce0552abe454257abef592fe3634"

fail() { echo "CatVoice: $*" >&2; exit 1; }

[ "$(id -u)" != "0" ] || fail "не запускайте через sudo: CatVoice ставится в папку пользователя."
[ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = "1" ] || \
  fail "нужен Mac на Apple Silicon (M1 и новее): для Intel нет нужных библиотек (torch)."
OSV="$(sw_vers -productVersion)"
[ "${OSV%%.*}" -ge 13 ] 2>/dev/null || fail "нужна macOS 13 Ventura или новее (у вас $OSV)."
[ -d "$HERE/CatVoice.app" ] && [ -d "$SRC/server" ] && [ -d "$SRC/model" ] || \
  fail "пакет неполный: запускайте install.sh из распакованного CatVoice-Mac-*.tar.gz."

echo "CatVoice $(cat "$SRC/VERSION" 2>/dev/null || echo '?') для Mac → $APP"
xattr -dr com.apple.quarantine "$SRC" 2>/dev/null || true   # если архив качали браузером
mkdir -p "$APP" "$STATE/logs" "$HOME/Library/LaunchAgents"

# прежний синтезатор (обновление) — остановить, пока меняем файлы
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || launchctl unload "$PLIST" 2>/dev/null || true

sha256() { shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1 || openssl dgst -sha256 -r "$1" | cut -d' ' -f1; }

# 1. Python 3.12 и пакеты (torch, pocket-tts — те же версии, что у сборок для Windows и Linux)
if [ "$(cat "$APP/python/.catvoice" 2>/dev/null || true)" != "$PY_VER" ]; then
  echo "Python 3.12 (~25 МБ)…"
  TMP="$(mktemp -d)"
  curl -fL --retry 3 --progress-bar -o "$TMP/python.tar.gz" "$PY_URL" || fail "не скачать Python — проверьте интернет и запустите ещё раз."
  [ "$(sha256 "$TMP/python.tar.gz")" = "$PY_SHA" ] || fail "Python скачался с ошибкой (не сошлась контрольная сумма) — запустите ещё раз."
  rm -rf "$APP/python" "$APP/venv"
  tar xzf "$TMP/python.tar.gz" -C "$APP"               # → $APP/python
  echo "$PY_VER" > "$APP/python/.catvoice"
  rm -rf "$TMP"
fi
[ -x "$APP/venv/bin/python" ] || "$APP/python/bin/python3" -m venv "$APP/venv"
echo "пакеты Python (~300 МБ при первой установке)…"
"$APP/venv/bin/python" -m pip install -q --disable-pip-version-check --only-binary :all: --no-deps \
  -r "$HERE/requirements.txt" || fail "пакеты Python не поставились — запустите ещё раз (докачает)."

# 2. программа: сервер, голоса (17 рас + актёры NPC), модель
for d in server voices model; do
  rm -rf "$APP/$d"
  cp -R "$SRC/$d" "$APP/$d"
done
find "$APP/server" -name '*.cmd' -delete
rm -rf "$APP/mac"
mkdir -p "$APP/mac"
for f in run.py relay.py ping.py check.sh uninstall.sh cvcheck README.md; do
  if [ -e "$HERE/$f" ]; then cp "$HERE/$f" "$APP/mac/"; fi
done
cp "$SRC/VERSION" "$SRC/THIRD_PARTY.md" "$APP/" 2>/dev/null || true

# 3. голоса в системе: CatVoice.app в «Программы» (нет прав на /Applications — в ~/Applications)
DEST=/Applications
[ -w "$DEST" ] || DEST="$HOME/Applications"
for d in /Applications "$HOME/Applications"; do                 # старая копия (и в другой папке) — убрать
  if [ -d "$d/CatVoice.app" ]; then rm -rf "$d/CatVoice.app" 2>/dev/null || true; fi
done
mkdir -p "$DEST"
ditto "$HERE/CatVoice.app" "$DEST/CatVoice.app"
xattr -dr com.apple.quarantine "$DEST/CatVoice.app" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "$DEST/CatVoice.app" 2>/dev/null || true
pkill -x CatVoiceVoices 2>/dev/null || true                    # старое расширение: следующая фраза — уже новым
open -g "$DEST/CatVoice.app" 2>/dev/null || true               # сообщает системе о голосах и сразу выходит
echo "голоса: $DEST/CatVoice.app"

# 4. синтезатор в фоне: агент пользователя, стартует при входе в систему
sed -e "s#@APP@#$APP#g" -e "s#@STATE@#$STATE#g" "$HERE/com.catvoice.server.plist" > "$PLIST"
start_agent() {
  launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && return 0
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true       # ещё не выгрузился после остановки — повторить
  sleep 2
  launchctl bootstrap "$DOMAIN" "$PLIST" 2>/dev/null && return 0
  launchctl load -w "$PLIST" 2>/dev/null
}
start_agent || fail "не запустить синтезатор (launchctl). Попробуйте выйти из системы и войти снова, затем ещё раз install.sh."
echo "синтезатор запущен (агент $LABEL); первый запуск — до пары минут…"

# 5. проверка без игры
if bash "$APP/mac/check.sh"; then
  echo
  echo "Готово. В игре: /catchat test — CatChat сам выберет голоса «CatVoice …»."
  echo "Снять: bash $APP/mac/uninstall.sh"
else
  echo
  echo "Не всё получилось. Пришлите в бот CatQuest вывод этой команды и файл $STATE/logs/agent.log"
  exit 1
fi
