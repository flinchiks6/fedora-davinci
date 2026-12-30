# mi9t-hackios — приложение-установщик

Графический установщик проекта [mi9t-hackios](../README.md): iOS 27 (Darwin 27)
на Xiaomi Mi 9T (davinci). Тёмный монохром, ничего лишнего.

Приложение — тонкая оболочка над тем же `scripts/install.sh` и upstream-командами:
каждая кнопка выполняет те же команды, что в [docs/BUILD-27.md](../docs/BUILD-27.md).
Логика намеренно живёт в скриптах, оболочка только запускает их и стримит вывод.

## Платформы

- **Linux x86_64** — нативно (bash).
- **Windows x64** — через WSL2: команды выполняются в дефолтном дистрибутиве.
  Приложение само ставит WSL2 и Ubuntu одной кнопкой на первом шаге — вручную
  настраивать ничего не надо (останется один раз придумать пароль Linux).
  Пути в приложении — домашние Linux-пути (`~/mi9t-hackios`).

## Сборка из исходников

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
оба варианта и укладывает их в черновик GitHub Release.

## Разработка

- `src/index.html` — интерфейс одним файлом (стили и логика инлайн; так превью
  не страдает от кэш-смеси версий) без шага сборки
  (Tauri отдаёт папку `src` напрямую). Открой `src/index.html` в браузере —
  включится демо-режим с имитацией логов, удобно смотреть дизайн.
- `src-tauri/src/main.rs` — команды `run_shell` (стриминг лога в событие `log`),
  `run_shell_capture`, `host_info`. Вся «умная» логика — в командах из интерфейса
  и в `scripts/install.sh`, здесь только исполнитель.
- Опасные шаги (запись GPT, запись системы) подтверждаются модальным диалогом,
  а «plan» всегда доступен отдельно от «write» — как в CLI.

## Дизайн

Чёрный фон, белый текст, один белый акцент. Шрифт — системный стек в духе iOS,
моноширинный для лога. Никаких цветов, теней-«желе» и лишних округлений:
строгие линии сетки, как у Vercel и Linear.
