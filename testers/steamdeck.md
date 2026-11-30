# CatChat на Steam Deck — проба

Нужны добровольцы со Steam Deck (или любым Linux), у кого стоит WoW Forever. Цель — проверить, заговорит ли озвучка
чата живыми голосами CatVoice под Linux. Если не заговорит — это тоже ценный результат, присылайте как есть.

**Что понадобится:** Steam Deck с WoW Forever (через Steam/Proton, PortProton, Lutris, Heroic или Bottles), около 3 ГБ свободного
места, интернет, 20–30 минут. Пароль администратора не нужен — всё ставится в домашнюю папку.

## 1. Рабочий стол и терминал

1. Нажмите кнопку Steam → «Питание» → «Переключиться на рабочий стол».
2. Откройте терминал: меню в левом нижнем углу → «Система» → **Konsole**.
   Команды ниже вставляются в Konsole сочетанием **Ctrl+Shift+V**, запускаются клавишей Enter.

## 2. Установщик Python (uv)

```
curl -LsSf https://astral.sh/uv/install.sh | sh
```
Когда закончит — **закройте Konsole и откройте снова** (чтобы она увидела новую программу).

## 3. CatVoice для Linux

1. Скачайте пакет: [CatVoice-Linux](https://github.com/daniilcathey/catvoice/releases/latest) (файл `CatVoice-Linux-….tar.gz`, около 730 МБ) в папку «Загрузки».
2. В Konsole:
   ```
   cd ~/Downloads && tar xzf CatVoice-Linux-*.tar.gz && bash catvoice/linux/install.sh
   ```
   Это 5–10 минут: скачиваются пакеты Python (~250 МБ). В конце будет «служба запущена».
3. Подождите минуту и проверьте:
   ```
   systemctl --user status catvoice
   ```
   Должно быть **active (running)**. Выход из просмотра — клавиша `q`.

## 4. Настроить WoW

1. **Закройте WoW**, если он запущен.
2. В Konsole:
   ```
   ~/.local/share/catvoice/venv/bin/python ~/.local/share/catvoice/linux/wine_setup.py --auto
   ```
   Программа сама найдёт WoW и напишет «реестр префикса: ок» и «включено winePlatformTTS». **Запомните строку
   «WoW …»** — это папка игры.
   Если написала «нашлось несколько» или «не нашёлся» — пришлите этот текст в бот, подскажем.
3. Проверка без игры (минута):
   ```
   ~/.local/share/catvoice/venv/bin/python ~/.local/share/catvoice/linux/wine_setup.py --auto --test
   ```
   В конце должно быть «ПРОВЕРКА: ок». Если нет — пришлите весь вывод в бот.

## 5. Аддон CatChat

Скачайте [CatChat с CurseForge](https://www.curseforge.com/wow/addons/catchat) (кнопка Download), распакуйте архив в папку игры из шага 4: `…/_forever_/Interface/AddOns/`
(чтобы получилось `…/AddOns/CatChat/CatChat.toc`).

## 6. Проверка в игре

1. Вернитесь в игровой режим (ярлык «Return to Gaming Mode» на рабочем столе), запустите WoW.
2. В чат игры:
   - `/catchat check` — должно быть **«Голоса CatVoice: 17»**. Сделайте скриншот.
   - `/catchat test` — должен прозвучать голос.
   - Поболтайте в /сказать или в группе пару минут: есть ли задержка, рвётся ли речь, нет ли подтормаживаний игры.

## 7. Что прислать

В бот **@CatQuestAudio_bot**, категория «💬 CatChat»:
- скриншот `/catchat check`;
- текст `/catchat report` (кнопка «Скопировать» в окне);
- в двух словах: звучит ли, как быстро после сообщения, не тормозит ли игра; модель Деки (LCD/OLED); через что запущен
  WoW (Steam, PortProton, Lutris, Heroic…);
- журнал синтезатора — вывод команды:
  ```
  tail -n 80 ~/.local/state/catvoice/logs/server.log
  ```

**Если голос не появился**, добавьте ещё вывод (в игре):
```
/run print(#C_VoiceChat.GetTtsVoices(), GetCVar("winePlatformTTS"))
```

## Как всё убрать

```
~/.local/share/catvoice/venv/bin/python ~/.local/share/catvoice/linux/wine_setup.py --auto --remove
bash ~/.local/share/catvoice/linux/install.sh --uninstall
```

Спасибо! Озвучка для Linux делается впервые, и каждый отчёт сильно помогает.
