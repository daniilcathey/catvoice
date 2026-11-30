"""Только для проверки на Mac (CI): правка чтения латиницы из F:/CatChat (30.11, «CatVoice» → «Катвойс», было «Катвоик»)
поверх textprep.py из пакета v0.2.0 — до выхода новой версии CatVoice.  python patch_textprep.py <путь к textprep.py>"""
import sys

p = sys.argv[1]
s = open(p, encoding="utf-8").read()
EDITS = [
    ('("ie", "и"), ("igh", "ай"), ("tion", "шн"), ("ng", "нг")]',
     '("ie", "и"), ("igh", "ай"), ("tion", "шн"), ("ng", "нг"),\n             ("oi", "ой"), ("oy", "ой"), ("oing", "оинг")]'),
    ('        lw = lw[:-1]  # немая e: mage → маг, game → гам (лучше, чем «маге»)',
     '        lw = lw[:-2] + "s" if lw[-2] == "c" else lw[:-1]  # немая e; перед ней c мягкая: voice → войс'),
]
for a, b in EDITS:
    if s.count(a) != 1:
        sys.exit(f"не нашёл: {a[:40]}")
    s = s.replace(a, b)
open(p, "w", encoding="utf-8", newline="\n").write(s)
sys.path.insert(0, p.rsplit("/", 1)[0])
import textprep  # noqa: E402
print("textprep:", textprep.translit_word("CatVoice"))
