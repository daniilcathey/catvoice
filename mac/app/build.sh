#!/bin/bash
# Сборка с бесплатной (ad-hoc) подписью: build/Release/CatVoice.app и утилита проверки ./cvcheck.
# Нужны Xcode, xcodegen и python3 (на машине сборки, не у игрока).
#   bash build.sh [<пакет catvoice/>]   — голоса и служебный голос «CatVoice ~ версия, модель N» берутся из пакета
#                                         (voices/voices.json, VERSION, model/shtorm-ru); без него — tools/voices.json
# Права расширения — только в project.yml: похоже, система запоминает те, с которыми подписал xcodebuild:
# переподпись другими правами после сборки на список голосов не влияет (диагностика 30.11).
set -eo pipefail
cd "$(dirname "$0")"
PKG="${1:-}"
command -v xcodegen >/dev/null || brew install xcodegen
VOICES=tools/voices.json; VER=0.2.0; MODEL=""
if [ -n "$PKG" ]; then
  [ -f "$PKG/voices/voices.json" ] && VOICES="$PKG/voices/voices.json"
  VER="$(cat "$PKG/VERSION")"; MODEL="$PKG/model/shtorm-ru"
fi
python3 tools/gen_voices.py "$VOICES" Extension/VoicesList.swift --version "$VER" ${MODEL:+--model-root "$MODEL"}
xcodegen generate
xcodebuild -project CatVoice.xcodeproj -target CatVoice -configuration Release \
  SYMROOT="$PWD/build" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= MARKETING_VERSION="$VER" \
  build > build.log 2>&1 || { grep -E "error:" -A3 build.log | head -80; exit 1; }
tail -1 build.log
B=build/Release/CatVoice.app
codesign --force --sign - --entitlements Extension/Extension.entitlements "$B/Contents/PlugIns/CatVoiceVoices.appex"
codesign --force --sign - --entitlements App/App.entitlements "$B"
codesign --verify --deep --strict "$B"
swiftc -O check.swift -o cvcheck
echo "собрано: $B, cvcheck ($VER)"
