#!/bin/bash
# Какой минимум действий нужен игроку: ставим .app и по шагам добавляем действия, после каждого — ./probe.
#   stages.sh <куда ставить: ~/Applications | /Applications> [quarantine]
# quarantine — пометить .app как скачанное браузером (так делает Safari/Chrome) и посмотреть, пустит ли Gatekeeper.
cd "$(dirname "$0")"
DEST="$1"; MODE="$2"
mkdir -p "$DEST"
cp -R build/Release/CatVoiceProbe.app "$DEST/" || sudo cp -R build/Release/CatVoiceProbe.app "$DEST/"
APP="$DEST/CatVoiceProbe.app"
if [ "$MODE" = quarantine ]; then
  xattr -w -r com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" "$APP" 2>/dev/null || \
    find "$APP" -exec xattr -w com.apple.quarantine "0081;$(printf %x "$(date +%s)");Safari;" {} \;
  xattr -l "$APP" | head -2
  spctl --assess --type execute -vv "$APP" 2>&1 | head -3
fi
check() {
  sleep 4
  ./probe > "stage_$1.txt" 2>&1
  local s; s=$(grep -E '^(FOUND_AV|FOUND_NS|SAMPLES)' "stage_$1.txt" | tr '\n' ' ')
  echo "STAGE $1 [$2]: $s"
  grep -q '^SAMPLES=[1-9]' "stage_$1.txt"
}
check 0 "только скопировано в $DEST" && exit 0
open "$APP"; echo "open: код $?"
check 1 "+ open приложения" && exit 0
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
check 2 "+ lsregister -f" && exit 0
pluginkit -a "$APP/Contents/PlugIns/CatVoiceProbeVoice.appex"; echo "pluginkit -a: код $?"
check 3 "+ pluginkit -a" && exit 0
pluginkit -e use -i com.catvoice.probe.voice
killall -9 AudioComponentRegistrar 2>/dev/null; open "$APP"
check 4 "+ pluginkit -e use, killall AudioComponentRegistrar, open" && exit 0
echo "--- pluginkit"; pluginkit -m -v -i com.catvoice.probe.voice
echo "--- log"; log show --last 2m --style compact --predicate 'eventMessage CONTAINS[c] "catvoice" OR process == "syspolicyd"' 2>/dev/null | tail -30
exit 1
