#!/bin/bash
# Пакет для Mac: CatVoice-Mac-<версия>.tar.gz (внутри catvoice/: server, voices, model, VERSION, THIRD_PARTY.md, mac/).
# Сервер, голоса и модель — из пакета Linux того же выпуска (они одинаковые), Mac-часть — из этой папки.
#   bash package.sh <распакованный catvoice/ из CatVoice-Linux-<версия>.tar.gz> <куда положить .tar.gz>
# Сначала build.sh (CatVoice.app и cvcheck).
set -eo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
LIN="$(cd "$1" && pwd)"; OUTDIR="$(mkdir -p "$2" && cd "$2" && pwd)"
VER="$(cat "$LIN/VERSION")"
W="$(mktemp -d)/catvoice"
mkdir -p "$W/mac"
for d in server voices model; do cp -R "$LIN/$d" "$W/$d"; done
cp "$LIN/VERSION" "$W/"; cp "$LIN/THIRD_PARTY.md" "$W/" 2>/dev/null || true
find "$W/server" \( -name '__pycache__' -o -name '*.cmd' \) -prune -exec rm -rf {} +
# правка чтения латиницы (30.11, «CatVoice» → «Катвойс»): до следующего выпуска сервера
python3 "$HERE/tools/patch_textprep.py" "$W/server/textprep.py"
M="$HERE/.."
cp "$M/install.sh" "$M/uninstall.sh" "$M/check.sh" "$M/run.py" "$M/relay.py" "$M/ping.py" \
   "$M/com.catvoice.server.plist" "$M/README.md" "$W/mac/"
grep -vE '^\s*#' "$LIN/linux/requirements.txt" | sed 's/+cpu//' > "$W/mac/requirements.txt"   # torch для Mac — с PyPI
ditto "$HERE/build/Release/CatVoice.app" "$W/mac/CatVoice.app"
cp "$HERE/cvcheck" "$W/mac/cvcheck"
chmod +x "$W/mac/"*.sh "$W/mac/cvcheck"
OUT="$OUTDIR/CatVoice-Mac-$VER.tar.gz"
COPYFILE_DISABLE=1 tar -C "$(dirname "$W")" -czf "$OUT" catvoice
rm -rf "$(dirname "$W")"
shasum -a 256 "$OUT"
ls -la "$OUT"
