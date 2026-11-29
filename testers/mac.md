# CatChat на Mac — проба (10 минут, ничего ставить не нужно)

Нужны добровольцы с Mac, у кого стоит WoW Forever. Цель — понять, через что Mac-клиент игры читает текст вслух: от этого
зависит, можно ли сделать озвучку чата живыми голосами (как CatVoice на Windows). Ничего, кроме аддона, ставить не нужно.

## 1. Аддон CatChat

Поставьте [CatChat с CurseForge](https://www.curseforge.com/wow/addons/catchat) (обычным способом, как любой аддон).

## 2. Список голосов системы

1. Откройте **Терминал**: Finder → Программы → Утилиты → Терминал.
2. Вставьте строку целиком (Cmd+V) и нажмите Enter:
   ```
   osascript -l JavaScript -e 'ObjC.import("AppKit");var o=[];try{var n=$.NSSpeechSynthesizer.availableVoices;for(var i=0;i<n.count;i++)o.push("NS "+n.objectAtIndex(i).js)}catch(e){o.push("NS ERR "+e)}try{ObjC.import("AVFoundation");var a=$.AVSpeechSynthesisVoice.speechVoices;for(var i=0;i<a.count;i++){var v=a.objectAtIndex(i);o.push("AV "+v.identifier.js+" | "+v.name.js+" | "+v.language.js)}}catch(e){o.push("AV ERR "+e)}o.join("\n")' > ~/Desktop/catvoice_mac.txt; (sw_vers; uname -m; sysctl -n hw.memsize) >> ~/Desktop/catvoice_mac.txt
   ```
   На рабочем столе появится файл **catvoice_mac.txt** — в нём список голосов и версия macOS. Ничего личного там нет.

## 3. Голоса в игре

Запустите WoW, вставьте в чат игры строку и нажмите Enter:
```
/run for _,v in ipairs(C_VoiceChat.GetTtsVoices()) do print(v.voiceID, v.name) end
```
Сделайте скриншот чата со списком.

## 4. Звучит ли чат

- `/catchat check` — скриншот окна.
- `/catchat test` — прозвучал ли голос и какой (женский, мужской, по-русски?).

**Нет русского голоса?** Системные настройки → Универсальный доступ → Устный контент → Системный голос → «Управлять
голосами…» → Русский → поставьте галочку у **Milena** (скачается). Перезапустите WoW и снова `/catchat test`.

## 5. Что прислать

В бот **@CatQuestAudio_bot**, категория «💬 CatChat»:
- файл **catvoice_mac.txt** с рабочего стола;
- скриншоты из шагов 3 и 4;
- в двух словах: какой Mac (M1/M2/M3 или Intel), прозвучал ли голос.

Спасибо! По этим данным станет понятно, делать ли CatVoice для Mac и каким способом.
