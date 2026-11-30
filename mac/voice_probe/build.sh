#!/bin/bash
# Сборка с ad-hoc подписью: build/Release/CatVoiceProbe.app и утилита ./probe. Нужны Xcode и xcodegen.
set -eo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project CatVoiceProbe.xcodeproj -target CatVoiceProbe -configuration Release \
  SYMROOT="$PWD/build" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build > build.log 2>&1 || {
  grep -E "error:" -A3 build.log | head -80; exit 1; }
tail -3 build.log
B=build/Release/CatVoiceProbe.app
codesign --force --sign - --entitlements Extension/Extension.entitlements "$B/Contents/PlugIns/CatVoiceProbeVoice.appex"
codesign --force --sign - --entitlements App/App.entitlements "$B"
codesign --verify --deep --strict "$B"
swiftc -O tools/probe.swift -o probe 2>/dev/null
