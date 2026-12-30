# Mi9T iOS — меню запуска с телефона (Android)

Красивое монохромное меню прямо в Android: показывает состояние iOS-установки
на телефоне и готовит запуск одной кнопкой. В стиле проекта: чёрный фон,
белый текст, ничего лишнего.

## Что умеет

- **Статус системы**: найден ли раздел `darwin` и его размер; лежат ли файлы
  запуска в `/sdcard/Hakios` (загрузчик, ядро, ramdisk — их кладёт туда
  приложение на ПК); есть ли root.
- **«Перезагрузить в fastboot»** — одной кнопкой перезагружает телефон в
  fastboot через `su` (нужен Magisk/root). Если root нет — честно говорит об
  этом и подсказывает перезагрузку кнопками. В persistent-режиме (постоянная
  загрузка iOS с телефона, см. BUILD-27) эта кнопка — ещё и путь к откату в
  Android: fastboot → flash стокового boot из бэкапа.
- **«Как запустить iOS»** — пошаговая инструкция прямо в приложении.
- Ссылки на сайт проекта и Telegram.

## Честно о границах (прочитай)

Полностью без компьютера iOS сейчас не загружается, и это меню загрузки не
отменяет: финальный `fastboot boot` — команду внешнего хоста — телефон сам
себе дать не может. Запись делается так: меню перезагружает телефон в
fastboot → подключаешь кабель к компьютеру → на компьютере жмёшь запуск в
десктопном приложении mi9t-hackios. Дальше iOS работает с телефона, а в конце
сессии телефон сам возвращается в Android.

Полностью автономная загрузка без ПК потребовала бы перепрошивки цепочки
загрузчика Android под UEFI-меню — это отдельный рискованный проект уровня
upstream, и он ломает гарантию «Android всегда цел и грузится сам». Здесь мы
этого специально не делаем.

## Сборка

Gradle не нужен. Требуется JDK 17 и Android SDK (platforms;android-34,
build-tools;34.0.0). Команды — те же, что в CI
[`.github/workflows/android-menu.yml`](../.github/workflows/android-menu.yml):

```sh
BT=$ANDROID_HOME/build-tools/34.0.0
JAR=$ANDROID_HOME/platforms/android-34/android.jar
mkdir -p out gen out/dex
$BT/aapt2 compile --dir android-app/res -o out/res.zip
$BT/aapt2 link -o out/app-unsigned.apk -I $JAR \
  --manifest android-app/AndroidManifest.xml --java gen out/res.zip
javac -encoding UTF-8 -cp $JAR -d out/classes $(find android-app/src gen -name '*.java')
$BT/d8 --lib $JAR --output out/dex $(find out/classes -name '*.class')
(cd out/dex && zip -q ../app-unsigned.apk classes.dex)
$BT/zipalign -p -f 4 out/app-unsigned.apk out/app-aligned.apk
# подпись своим ключом:
$BT/apksigner sign --ks my.keystore --out mi9t-hackios-android.apk out/app-aligned.apk
```

CI собирает debug-подписанный APK вручную запуском workflow
«Android menu APK» и прикладывает его к релизу `app-v1.0.0` файлом
`mi9t-hackios-android.apk`.

## Устройство кода

Один экран без внешних библиотек (только framework API, minSdk 26):
`src/com/mi9t/hackios/menu/MainActivity.java`. Иконки — из общей
`site/assets/favicon-v3.png`, нарезаны по плотностям в `res/mipmap-*`.
