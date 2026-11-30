"""voices.json сервера CatVoice → Extension/VoicesList.swift (список голосов расширения, вшит в код при сборке).
python3 tools/gen_voices.py [voices.json] [выход.swift]"""
import json
import sys

src = sys.argv[1] if len(sys.argv) > 1 else "tools/voices.json"
dst = sys.argv[2] if len(sys.argv) > 2 else "Extension/VoicesList.swift"
ORDER = ["human", "dwarf", "nightelf", "gnome", "orc", "scourge", "tauren", "troll", "narrator"]


def rank(vid):
    return next((i for i, p in enumerate(ORDER) if vid.startswith(p)), len(ORDER)), vid


voices = json.load(open(src, encoding="utf-8"))
rows = [f'        CVVoice(id: {json.dumps(k)}, name: {json.dumps(voices[k]["name"], ensure_ascii=False)}),'
        for k in sorted(voices, key=rank)]
with open(dst, "w", encoding="utf-8", newline="\n") as f:
    f.write("// Создан tools/gen_voices.py из voices.json сервера — не править руками.\n")
    f.write("enum CVVoicesList {\n    static let all: [CVVoice] = [\n" + "\n".join(rows) + "\n    ]\n}\n")
print(f"{dst}: {len(rows)} голосов")
