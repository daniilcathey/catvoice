#!/bin/bash
# Сборка с ad-hoc подписью: build/Release/CatVoiceProbe.app и утилита ./probe. Нужны Xcode и xcodegen.
# CV_VARIANT (проба): bare — только песочница (как шаг 1); noexc — без исключения песочницы для чтения ~/.local/state/catvoice; ascii — латинские имена голосов;
# sr22050 — частота 22050 Гц, как у голоса-тона шага 1.
set -eo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || brew install xcodegen
if [ "$CV_VARIANT" = legacy ]; then   # проба: код голоса-тона шага 1 при нынешнем проекте
  mv Extension/CatVoiceUnit.swift tools/CatVoiceUnit.swift.off
  cp tools/legacy_ProbeVoice.swift.txt Extension/ProbeVoice.swift
fi
xcodegen generate
FLAGS=""
[ "$CV_VARIANT" = ascii ] && FLAGS="-DCV_ASCII"
[ "$CV_VARIANT" = sr22050 ] && FLAGS="-DCV_SR22050"
xcodebuild -project CatVoiceProbe.xcodeproj -target CatVoiceProbe -configuration Release \
  SYMROOT="$PWD/build" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= OTHER_SWIFT_FLAGS="$FLAGS" \
  build > build.log 2>&1 || { grep -E "error:" -A3 build.log | head -80; exit 1; }
tail -3 build.log
B=build/Release/CatVoiceProbe.app
if [ "$CV_VARIANT" = noexc ] || [ "$CV_VARIANT" = bare ]; then
  /usr/libexec/PlistBuddy -c "Delete :com.apple.security.temporary-exception.files.home-relative-path.read-only" \
    Extension/Extension.entitlements
fi
if [ "$CV_VARIANT" = bare ]; then   # как у голоса-тона шага 1: только песочница
  /usr/libexec/PlistBuddy -c "Delete :com.apple.security.network.client" Extension/Extension.entitlements
fi
codesign --force --sign - --entitlements Extension/Extension.entitlements "$B/Contents/PlugIns/CatVoiceProbeVoice.appex"
codesign --force --sign - --entitlements App/App.entitlements "$B"
codesign --verify --deep --strict "$B"
echo "--- ресурсы расширения"
ls "$B/Contents/PlugIns/CatVoiceProbeVoice.appex/Contents/Resources" 2>&1 | head
swiftc -O tools/probe.swift -o probe 2>/dev/null
