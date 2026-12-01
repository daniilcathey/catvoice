#!/bin/bash
# Снять CatVoice с Mac: синтезатор (агент launchd), CatVoice.app с голосами, папку программы.
# Кеш и ключ в ~/.local/state/catvoice остаются (удалить можно вручную).
#   bash ~/.local/share/catvoice/mac/uninstall.sh
APP="${CATVOICE_HOME:-$HOME/.local/share/catvoice}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/catvoice"
LABEL=com.catvoice.server
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
for d in /Applications "$HOME/Applications"; do
  a="$d/CatVoice.app"
  [ -d "$a" ] || continue
  pluginkit -r "$a/Contents/PlugIns/CatVoiceVoices.appex" 2>/dev/null || true
  "$LSREG" -u "$a" 2>/dev/null || true
  rm -rf "$a" || echo "не удалить $a — удалите его вручную (в Корзину)"
done
pkill -x CatVoiceVoices 2>/dev/null || true
killall -9 AudioComponentRegistrar 2>/dev/null || true   # список голосов системы — перечитать без нас
rm -rf "$APP"
rm -rf "$STATE/mac"
echo "CatVoice снят. Кеш и ключ остались в $STATE (удалить можно вручную)."
