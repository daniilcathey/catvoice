"""Посредник CatVoice для macOS: голосовое расширение ↔ сервер CatVoice.

Зачем: macOS не показывает голоса расширения Speech Synthesis Provider, если у него есть право сети
(com.apple.security.network.client) — проверено в CI 30.11. Поэтому расширение не ходит на TCP 127.0.0.1:47231
само, а пишет запрос файлом в ~/.local/state/catvoice/mac/req/ (право песочницы — только эта папка), а посредник
(обычный процесс, без песочницы) пересылает его серверу тем же протоколом, что у движка Windows/Linux
(4 байта длины + JSON с ключом auth; ответ — кадры A/E/X), и кладёт звук в mac/out/<id>.pcm по мере прихода,
в конце — mac/out/<id>.end (JSON кадра E или X). Отмена — файл req/<id>.cancel.
Живость — mac/relay.alive (обновляется раз в секунду): расширение не ждёт, если посредник не запущен.

    python mac/relay.py [--port 47231]      (запускает mac/run.py из агента launchd вместе с сервером)
"""
import argparse
import json
import os
import socket
import struct
import threading
import time

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "catvoice")
D = os.path.join(STATE, "mac")
REQ, OUT = os.path.join(D, "req"), os.path.join(D, "out")
ALIVE = os.path.join(D, "relay.alive")
KEEP = os.environ.get("CATVOICE_KEEP_PCM")   # для проверки: копия звука сервера как есть (<n>_<голос>.pcm)
VERBOSE = os.environ.get("CATVOICE_RELAY_SSML") == "1"   # для проверки: SSML от системы — в журнал


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def read_exact(s, n):
    b = b""
    while len(b) < n:
        c = s.recv(n - len(b))
        if not c:
            raise ConnectionError("сервер закрыл соединение")
        b += c
    return b


def write_end(rid, obj):
    tmp = os.path.join(OUT, rid + ".end.tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False)
    os.replace(tmp, os.path.join(OUT, rid + ".end"))


def serve(rid, path, port, key, counter):
    t0 = time.time()
    end = {"error": "relay"}
    pcm_bytes = 0
    r = {}
    try:
        with open(path, encoding="utf-8") as f:
            r = json.load(f)
        os.remove(path)
        req = {"op": "speak", "id": counter, "voice": str(r.get("voice", "human-m")), "text": str(r.get("text", "")),
               "rate": int(r.get("rate", 0)), "auth": key}
        body = json.dumps(req, ensure_ascii=False).encode("utf-8")
        cancel = os.path.join(REQ, rid + ".cancel")
        with socket.create_connection(("127.0.0.1", port), timeout=5) as s, \
                open(os.path.join(OUT, rid + ".pcm"), "ab", buffering=0) as pcm:
            s.settimeout(60)
            s.sendall(struct.pack("<I", len(body)) + body)
            while True:
                if os.path.exists(cancel):
                    end = {"error": "cancel"}
                    break
                head = read_exact(s, 5)
                kind, n = head[:1], struct.unpack("<I", head[1:5])[0]
                data = read_exact(s, n) if n else b""
                if kind == b"A":
                    pcm.write(data)
                    if KEEP:
                        with open(os.path.join(KEEP, f"{counter}_{req['voice']}.pcm"), "ab") as k:
                            k.write(data)
                    pcm_bytes += len(data)
                elif kind in (b"E", b"X"):
                    end = json.loads(data or b"{}")
                    break
    except (OSError, ValueError, ConnectionError) as e:
        end = {"error": f"{type(e).__name__}: {e}"}
    finally:
        write_end(rid, end)
        try:
            os.remove(os.path.join(REQ, rid + ".cancel"))
        except OSError:
            pass
        log(f"{rid[:8]} {r.get('voice', '?')} rate={r.get('rate', 0)}: {pcm_bytes // 2} сэмплов за {time.time() - t0:.2f} с, "
            f"{end}" + (f" | ssml: {r['ssml']}" if VERBOSE and r.get("ssml") else ""))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=47231)
    a = ap.parse_args()
    for p in (REQ, OUT):
        os.makedirs(p, exist_ok=True)
    key = open(os.path.join(STATE, "auth.key"), encoding="ascii").read().strip()
    log("посредник CatVoice:", D)
    counter = 0
    last_alive = last_clean = 0.0
    while True:
        now = time.time()
        if now - last_alive >= 1:
            with open(ALIVE, "w") as f:
                f.write(str(os.getpid()))
            last_alive = now
        if now - last_clean >= 30:   # хвосты, которые расширение не убрало (упало, отменили)
            for name in os.listdir(OUT):
                p = os.path.join(OUT, name)
                try:
                    if now - os.path.getmtime(p) > 120:
                        os.remove(p)
                except OSError:
                    pass
            last_clean = now
        for name in os.listdir(REQ):
            if not name.endswith(".json"):
                continue
            rid = name[:-5]
            taken = os.path.join(REQ, rid + ".taken")
            try:
                os.replace(os.path.join(REQ, name), taken)
            except OSError:
                continue
            counter += 1
            threading.Thread(target=serve, args=(rid, taken, a.port, key, counter), daemon=True).start()
        time.sleep(0.01)


if __name__ == "__main__":
    main()
