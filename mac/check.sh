#!/bin/bash
# Проверка CatVoice на Mac без игры (её же зовёт install.sh): синтезатор отвечает, посредник жив, macOS видит голоса,
# фраза синтезируется через систему (как её попросит WoW). В конце — «ПРОВЕРКА: ок» или что не так.
#   bash ~/.local/share/catvoice/mac/check.sh
APP="${CATVOICE_HOME:-$HOME/.local/share/catvoice}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/catvoice"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$APP/venv/bin/python"

bad() {
  echo "ПРОВЕРКА: $*"
  echo "журнал синтезатора: $STATE/logs/agent.log"
  exit 1
}

[ -x "$PY" ] || bad "CatVoice не установлен (нет $PY) — запустите install.sh."
"$PY" "$HERE/ping.py" "${CATVOICE_WAIT:-300}" >/dev/null 2>&1 || bad "синтезатор не запустился."

alive=0
for _ in $(seq 1 20); do
  m=$(stat -f %m "$STATE/mac/relay.alive" 2>/dev/null || echo 0)
  if [ $(( $(date +%s) - m )) -lt 5 ]; then alive=1; break; fi
  sleep 1
done
[ "$alive" = 1 ] || bad "посредник не запущен (голоса будут молчать)."

out=""
for _ in $(seq 1 10); do
  out=$("$HERE/cvcheck" list 2>&1)
  echo "$out" | grep -q 'FOUND_AV=true' && break
  sleep 3
done
echo "$out" | grep -q 'FOUND_AV=true' || bad "macOS не видит голоса CatVoice: есть ли CatVoice.app в «Программах»?"
count=$(echo "$out" | sed -n 's/.*COUNT_AV=\([0-9]*\).*/\1/p')

res=$("$HERE/cvcheck" av human-m "$STATE/check.wav" "Проверка голоса CatVoice." 2>&1) || \
  bad "голос не ответил: $(echo "$res" | tail -1)"
echo "голосов CatVoice в системе: $count; фраза: $(echo "$res" | grep -o 'DUR=[0-9.]*' | cut -d= -f2) с звука"
echo "ПРОВЕРКА: ок"
