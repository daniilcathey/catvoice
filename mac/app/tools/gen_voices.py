"""voices.json сервера CatVoice → Extension/VoicesList.swift (список голосов расширения, вшит в код при сборке).
    python3 tools/gen_voices.py <voices.json> <выход.swift> [--version 0.2.0] [--model-root <пакет>/model/shtorm-ru]
Плюс служебный голос «CatVoice ~ <версия>, модель <N>», как у установщика Windows (install.ps1): по нему аддон CatChat
узнаёт, какая программа и модель стоят (Voices.ParseServiceName). Говорит он рассказчиком."""
import argparse
import json
import os

ORDER = ["human", "dwarf", "nightelf", "gnome", "orc", "scourge", "tauren", "troll", "narrator"]


def rank(vid):
    return next((i for i, p in enumerate(ORDER) if vid.startswith(p)), len(ORDER)), vid


def model_number(root):
    """Как CV-ModelNumber в install/common.ps1: current.json → ru.current → <id>/manifest.json → number."""
    try:
        cur = json.load(open(os.path.join(root, "current.json"), encoding="utf-8"))["ru"]["current"]
        return json.load(open(os.path.join(root, cur, "manifest.json"), encoding="utf-8"))["number"]
    except (OSError, KeyError, TypeError, ValueError):
        return None


ap = argparse.ArgumentParser()
ap.add_argument("src")
ap.add_argument("dst")
ap.add_argument("--version", default="")
ap.add_argument("--model-root", default="")
a = ap.parse_args()

voices = json.load(open(a.src, encoding="utf-8"))
rows = [f'        CVVoice(id: {json.dumps(k)}, name: {json.dumps(voices[k]["name"], ensure_ascii=False)}),'
        for k in sorted(voices, key=rank)]
service = ""
if a.version:
    n = model_number(a.model_root) if a.model_root else None
    service = f"CatVoice ~ {a.version}" + (f", модель {n}" if n is not None else "")
    rows.append(f'        CVVoice(id: "service", name: {json.dumps(service, ensure_ascii=False)}),')
with open(a.dst, "w", encoding="utf-8", newline="\n") as f:
    f.write("// Создан tools/gen_voices.py из voices.json сервера — не править руками.\n")
    f.write("enum CVVoicesList {\n")
    f.write(f"    static let version = {json.dumps(a.version or '0')}\n")
    f.write("    static let all: [CVVoice] = [\n" + "\n".join(rows) + "\n    ]\n}\n")
print(f"{a.dst}: {len(rows)} голосов" + (f", служебный «{service}»" if service else ""))
