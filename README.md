# Протокол «Искра»

Версия 0.71.0 · сборка 102

[Скачать весь проект одним ZIP](https://github.com/hjj96/Iskra/releases/download/v0.71.0/Iskra-0.71.0-full-source.zip)

## Запуск на iPhone или в симуляторе

1. Откройте [ios/Iskra.xcodeproj](ios/Iskra.xcodeproj) в Xcode 16 или новее на Mac.
2. Выберите схему **Iskra** и симулятор iPhone с iOS 17 или новее. Для запуска на подключённом iPhone выберите команду разработчика в **Signing & Capabilities**.
3. Нажмите **⌘R**.

[Описание iOS-версии](ios/README.md) · [Проверки перед выпуском](ios/RELEASE.md)

## Веб-версия

В корне проекта выполните `python3 -m http.server 8000 --bind 127.0.0.1`. Откройте [игру](http://127.0.0.1:8000/iskra/) или [мастерскую](http://127.0.0.1:8000/iskra/workshop.html).

## Сервисы и проверки

- [Сервер галереи](services/iskra-gallery/README.md) подключается отдельно.
- Для проверки ресурсов и API галереи выполните `python3 -B ios/Tools/release-preflight.py`.
- Шаблон GitHub Actions сохранён в `.github/iskra-ios.yml.example`. В полном ZIP он находится в исходном каталоге `.github/workflows/`.
