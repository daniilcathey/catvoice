"""CatVoice для macOS: сервер синтеза и посредник для голосового расширения — один процесс для launchd.

Агент ~/Library/LaunchAgents/com.catvoice.server.plist (RunAtLoad, KeepAlive) запускает этот файл питоном из venv
(не системным python3: на чистом Mac это заглушка, которая просит поставить инструменты Xcode). Здесь:
  1) сервер CatVoice на TCP 127.0.0.1:47231 (тот же, что на Linux; ключ запросов он пишет в ~/.local/state/catvoice);
  2) когда ключ готов — посредник mac/relay.py (расширение ↔ сервер через файлы);
  3) упал любой из двух — гасим второй и выходим с ошибкой: launchd поднимет оба заново.
"""
import os
import signal
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "catvoice")
PORT = os.environ.get("CATVOICE_PORT", "47231")
THREADS = os.environ.get("CATVOICE_THREADS", "2")
procs = []


def log(*a):
    print(time.strftime("%Y-%m-%d %H:%M:%S"), "run:", *a, flush=True)


def stop(*_):
    for p in procs:
        if p.poll() is None:
            p.terminate()
    deadline = time.time() + 8
    for p in procs:
        try:
            p.wait(max(0.1, deadline - time.time()))
        except subprocess.TimeoutExpired:
            p.kill()


def on_term(*_):
    log("остановка")
    stop()
    sys.exit(0)


def main():
    signal.signal(signal.SIGTERM, on_term)
    signal.signal(signal.SIGINT, on_term)
    os.makedirs(STATE, exist_ok=True)
    py = sys.executable
    server = subprocess.Popen([py, "-X", "utf8", os.path.join(APP, "server", "catvoice_server.py"),
                               "--listen", f"tcp:127.0.0.1:{PORT}", "--threads", THREADS], cwd=APP)
    procs.append(server)
    log(f"сервер pid {server.pid}, порт {PORT}, потоков {THREADS}")
    key = os.path.join(STATE, "auth.key")
    t0 = time.time()
    while not (os.path.exists(key) and os.path.getsize(key) > 0):
        if server.poll() is not None or time.time() - t0 > 180:
            log("сервер не создал ключ", key, "— выхожу")
            stop()
            sys.exit(1)
        time.sleep(0.5)
    relay = subprocess.Popen([py, "-X", "utf8", os.path.join(HERE, "relay.py"), "--port", PORT], cwd=APP)
    procs.append(relay)
    log(f"посредник pid {relay.pid}")
    while True:
        for p, name in ((server, "сервер"), (relay, "посредник")):
            if p.poll() is not None:
                log(f"{name} завершился с кодом {p.returncode} — перезапуск через launchd")
                stop()
                sys.exit(1)
        time.sleep(2)


if __name__ == "__main__":
    main()
