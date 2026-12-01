"""Ждать готовности сервера CatVoice на TCP 127.0.0.1:47231 (протокол движка: 4 байта длины + JSON с ключом auth;
ответ на ping — кадр P). Зовут mac/check.sh и установщик.  python ping.py [секунд] → код 0, когда ready=true."""
import json
import os
import socket
import struct
import sys
import time

KEY = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "catvoice", "auth.key")


def ping():
    key = open(KEY, encoding="ascii").read().strip()
    with socket.create_connection(("127.0.0.1", 47231), timeout=5) as s:
        body = json.dumps({"op": "ping", "auth": key}).encode()
        s.sendall(struct.pack("<I", len(body)) + body)
        head = b""
        while len(head) < 5:
            head += s.recv(5 - len(head)) or b"x" * 5
        kind, n = head[:1], struct.unpack("<I", head[1:5])[0]
        data = b""
        while len(data) < n:
            chunk = s.recv(n - len(data))
            if not chunk:
                break
            data += chunk
        return kind, json.loads(data or b"{}")


deadline = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 300)
last = None
while time.time() < deadline:
    try:
        kind, r = ping()
        last = (kind, {k: r.get(k) for k in ("ready", "error", "backend", "model", "voices", "stress", "version")})
        if r.get("ready"):
            print("сервер готов:", last)
            sys.exit(0)
    except (OSError, ValueError) as e:
        last = repr(e)
    time.sleep(3)
print("сервер не готов:", last)
sys.exit(1)
