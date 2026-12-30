# mi9t-hackios — приложение для прошивки с ПК и восстановления

Десктопное приложение проекта [mi9t-hackios](../README.md) для Xiaomi Mi 9T (davinci):
**iOS больше не собирается приложением**. Оно прошивает готовый PC-архив с компьютера
по adb/fastboot и восстанавливает Android из папки бэкапов разделов. Тёмный монохром,
один шаг — одна задача — одна кнопка.

Приложение — тонкая оболочка над shell-командами (Linux напрямую, Windows — через WSL2):
вся опасность и проверки живут в командах интерфейса и в `scripts/`, оболочка только
выполняет их и стримит вывод в журнал.

## PC-архив (не для рекавери)

Архив собирается один раз скриптом `scripts/make-pc-package.sh` из уже готовых образов
(сборка iOS остаётся скриптовой работой вне приложения):

```sh
./scripts/persistent.sh --img-only --resident=work/ios27/flashboot.apfs   # boot.img, как раньше
./scripts/make-pc-package.sh --tar
# результат: work/pc-flash/HackiOS-davinci-pc.tar (+ распакованный каталог рядом)
```

Внутри `HackiOS-davinci-pc/`:

- `boot.img` — persistent-образ iOS (пишется в раздел `boot`);
- `system.apfs` — образ системы iOS (пишется в раздел `darwin`);
- `stock-boot.img` — стоковый Android boot для отката, если нашёлся/указан;
- `gpt-head.bin`, `gpt-tail.bin` — стоковая GPT (32 записи);
- `gpt-head-new.bin`, `gpt-tail-new.bin` — сгенерированная 33-записная GPT с `darwin`;
- `sha256sums.txt`, `manifest.txt`, `README.txt`.

Это **не TWRP-zip**: через Install в рекавери пакет не ставится (и не должен — раньше
рекавери-unzip не дочитывал ZIP64-образ системы). Пакет открывает именно это приложение:
каталогом или `.tar`/`.zip` (архив распаковывается рядом в `<имя>.unpacked`).

## Папка бэкапов разделов

Шаг 2 снимает набор в `work/backups/<ГГГГММДД-ЧЧММСС>/` и обновляет ссылку `latest`:

- `gpt-head.bin`, `gpt-tail.bin` — текущая GPT телефона (6+5 блоков LBA);
- `boot.img`, `recovery.img`, `dtbo.img`, `vbmeta.img`, `vbmeta_system.img`,
  `vendor_boot.img` — что реально есть на телефоне (с учётом слота `_a/_b`);
- `info.txt` — устройство, слот, откуда снят каждый раздел;
- `sha256sums.txt` — суммы набора.

Целиком `userdata` в этот бэкап **не входит** (шифр metadata + размер на весь диск):
файлы/приложения Android по-прежнему страхует отдельный OrangeFox Backup
(Restore → только Data). Бэкап разделов нужен, чтобы вернуть boot/GPT/служебные разделы.

## Мастер из пяти шагов

1. **Подготовка**: на Windows — WSL2+Ubuntu одной кнопкой (один раз придумать пароль Linux);
   проверка телефона по adb/fastboot (davinci), перезагрузка в recovery/fastboot.
2. **Архив и бэкап**: указать PC-архив и папку бэкапов → «Проверить архив»
   (распаковка при необходимости, манифест и `sha256sum -c`, без сборки) → «Снять бэкапы разделов».
3. **Прошивка с ПК**: plan сверяет пакет, бэкапы и текущую GPT (стоковая → применит 33-записную,
   уже новая → пропустит, чужая → отказ без записей). Write по фазам: залить файлы пакета в
   `/data/media/0/hackios-pc/` (путь, который видит OrangeFox), применить GPT при необходимости,
   если после разметки `/data` не читается — архивная очистка userdata (`fastboot erase userdata`,
   снять `dm-5`, device-side `make_f2fs`, mount), перезалить файлы, записать `boot`+`system.apfs`
   через `dd` в recovery и сверить хеши перечитанного с диска.
4. **Восстановление**: выбрать набор бэкапов (`latest` по умолчанию), галочками — boot
   (стоковый из архива приоритетнее, иначе из бэкапа), GPT, dtbo/vbmeta*, recovery, а также
   «отформатировать userdata на полный размер». Plan проверяет суммы набора и GPT;
   write заливает образы в `/tmp` телефона, пишет разделы, возвращает стоковую GPT,
   перезагружается в recovery и при отмеченном форматировании пересоздаёт userdata на весь диск
   (старые metadata-ключи в этом потоке чистятся, если мешают).
5. **Финиш**: проверка состояния разделов и Reboot System/Recovery одной кнопкой.

Опасные записи подтверждаются модальным диалогом; plan всегда отделен от write.
Если OrangeFox не монтирует `/data` после разметки и GUI-вайп недоступен — приложение
автоматически идёт архивным fallback из [docs/BUILD-27.md](../docs/BUILD-27.md)
(шаг 6.5, «ручная очистка userdata»); это отключается галочкой на шаге 3.

## Платформы

- **Linux x86_64** — нативно (bash).
- **Windows x64** — через WSL2: команды выполняются в дефолтном дистрибутиве Ubuntu.
  Пути в приложении — домашние Linux-пути (`~/mi9t-hackios`).

## Сборка приложения из исходников

Нужны Rust (stable) и, для Linux, системные библиотеки Tauri/WebKitGTK:

```sh
# Linux (Ubuntu/Debian)
sudo apt install libwebkit2gtk-4.1-dev libgtk-3-dev libayatana-appindicator3-dev \
  librsvg2-dev libssl-dev build-essential curl wget file
cargo install tauri-cli --version "^2"
cd app && cargo tauri build        # .deb / .AppImage в src-tauri/target/release/bundle/
```

Windows: Rust + Microsoft C++ Build Tools + WebView2 (обычно уже в системе), затем
`cd app && cargo tauri build` — получатся `.msi`/`.exe` установщик.

CI: workflow `app-release.yml` (ручной запуск, матрица ubuntu/windows) собирает
оба варианта и публикует их в GitHub Release (тег `app-v*`).

## Разработка

- `src/index.html` — интерфейс одним файлом (стили и логика инлайн; так превью
  не страдает от кэш-смеси версий) без шага сборки
  (Tauri отдаёт папку `src` напрямую). Открой `src/index.html` в браузере —
  включится демо-режим с имитацией логов, удобно смотреть дизайн.
- `src-tauri/src/main.rs` — команды `run_shell` (стриминг лога в событие `log`),
  `run_shell_capture`, `host_info`, `run_native` (Windows `cmd /C` для
  `wsl --install` и запуска Ubuntu) и `wsl_status` (проверка WSL). Вся «умная» логика — в командах из интерфейса,
  в `scripts/make-pc-package.sh` и в архивном fallback из BUILD-27; здесь только исполнитель.
- Android-меню (`android-app/`) остаётся отдельной телефонной оболочкой и этим мастером не затрагивается.

## Дизайн

Чёрный фон, белый текст, один белый акцент. Шрифт — системный стек в духе iOS,
моноширинный для лога. Никаких цветов, теней-«желе» и лишних округлений:
строгие линии сетки, как у Vercel и Linear.
