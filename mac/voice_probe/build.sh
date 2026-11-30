#!/bin/bash
# Сборка с ad-hoc подписью: build/Release/CatVoiceProbe.app и утилита ./probe. Нужны Xcode и xcodegen.
# CV_VARIANT (проба): bare — только песочница (как шаг 1); noexc — без исключения песочницы для чтения ~/.local/state/catvoice;
# ascii — латинские имена голосов; sr22050 — частота 22050 Гц; legacy — код голоса-тона шага 1; pname — имя AU как в шаге 1;
# legacyall — шаг 1 целиком (код, права, имя AU).
set -eo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || brew install xcodegen
V="$CV_VARIANT"
if [ "$V" = legacy ] || [ "$V" = legacyall ]; then
  mv Extension/CatVoiceUnit.swift tools/CatVoiceUnit.swift.off
  cp tools/legacy_ProbeVoice.swift.txt Extension/ProbeVoice.swift
else
  python3 tools/gen_voices.py tools/voices.json Extension/VoicesList.swift
fi
xcodegen generate
if [ "$V" = pname ] || [ "$V" = legacyall ]; then
  P=Extension/Info.plist
  /usr/libexec/PlistBuddy -c "Set :NSExtension:NSExtensionAttributes:AudioComponents:0:name CatVoice: Probe" "$P"
  /usr/libexec/PlistBuddy -c "Set :NSExtension:NSExtensionAttributes:AudioComponents:0:description CatVoice probe voice" "$P"
fi
FLAGS=""
[ "$V" = ascii ] && FLAGS="-DCV_ASCII"
[ "$V" = sr22050 ] && FLAGS="-DCV_SR22050"
xcodebuild -project CatVoiceProbe.xcodeproj -target CatVoiceProbe -configuration Release \
  SYMROOT="$PWD/build" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= OTHER_SWIFT_FLAGS="$FLAGS" \
  build > build.log 2>&1 || { grep -E "error:" -A3 build.log | head -80; exit 1; }
tail -3 build.log
B=build/Release/CatVoiceProbe.app
if [ "$V" = noexc ] || [ "$V" = bare ] || [ "$V" = legacyall ]; then
  /usr/libexec/PlistBuddy -c "Delete :com.apple.security.temporary-exception.files.home-relative-path.read-only" \
    Extension/Extension.entitlements
fi
if [ "$V" = bare ] || [ "$V" = legacyall ]; then   # как у голоса-тона шага 1: только песочница
  /usr/libexec/PlistBuddy -c "Delete :com.apple.security.network.client" Extension/Extension.entitlements
fi
codesign --force --sign - --entitlements Extension/Extension.entitlements "$B/Contents/PlugIns/CatVoiceProbeVoice.appex"
codesign --force --sign - --entitlements App/App.entitlements "$B"
codesign --verify --deep --strict "$B"
echo "--- AU расширения"
plutil -p "$B/Contents/PlugIns/CatVoiceProbeVoice.appex/Contents/Info.plist" | grep -E '"(name|description|subtype)"'
ls "$B/Contents/PlugIns/CatVoiceProbeVoice.appex/Contents/Resources" 2>/dev/null | head || true
swiftc -O tools/probe.swift -o probe 2>/dev/null
