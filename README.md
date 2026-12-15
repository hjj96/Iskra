# Протокол «Искра»

Версия для проверки 0.77.0 · сборка 109

[Скачать весь проект одним ZIP](https://github.com/hjj96/Iskra/archive/refs/heads/feature/iskra-077.zip)

[План интерфейса и проверки](ios/Docs/Iskra-Blueprint-plan.md) · [Макет ангара и боя](ios/Docs/Iskra-interface.png) · [Показ сборок](ios/Docs/Iskra-hangar.mp4) · [Установка модулей](ios/Docs/Iskra-fitting.mp4)

Нажмите **В бой!**, чтобы начать быструю вылазку. Для выбора карты переключитесь на **Кампанию**. Примеры в ангаре показывают возможные трансформации. В забег отправляется выбранный пилот со стартовой сборкой.

[Припасы и тайник до и после](ios/Docs/Iskra-containers.png) · [Находки в движении](ios/Docs/Iskra-loot.mp4) · [Сравнение с 0.75](ios/Docs/Iskra-loot.png) · [Что проверить на iPhone](ios/README.md)

[Освещение арен](ios/Docs/Iskra-light.png) · [Эффекты попадания](ios/Docs/Iskra-contacts.png)

[Монтаж оружия](ios/Docs/Iskra-weapons.mp4) · [Трансформация шасси](ios/Docs/Iskra-transformation.mp4)

В ангаре откройте **Цель сборки → Весь робот**. Выберите один из пяти обликов и посмотрите, какие ветки нужны для сборки.

[Сравнить пять обликов спереди и сзади](ios/Docs/Iskra-forms.png) · [Открыть таблицу аудита](ios/Docs/Iskra-audit-status-073.xlsx)

Нажмите **Робот** во время забега, чтобы осмотреть текущую 3D-сборку и открыть карту развития. [Сравнить силуэты роботов](ios/Docs/Iskra-3D.png).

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
- Шаблон GitHub Actions сохранён в `.github/iskra-ios.yml.example`. В ZIP этой ветки он лежит там же.
