# Как устроен Glowrim для Windows 0.3.0

Файл для тех, кто меняет код. Интерфейсы описаны в заголовках, здесь только границы и порядок.

## Слои

- `core/`: чистая логика на C++20 без `windows.h`. Собирается и тестируется на Mac и на Windows.
- `win/`: тонкая обертка Win32. Решений в ней быть не должно: прочитать систему, позвать `core`, показать.
- Один поток с окнами. Исключения не выходят из `App::proc`. Память и дескрипторы закрываются в деструкторах.
- Сеть только по нажатию «Проверить обновления»: один запрос списка выпусков без данных о человеке. Весь код в `win/update.cpp`.
- Клавиши не читаем и не перехватываем. «Потише, пока печатаю» видит только время последнего ввода и неподвижную мышь.

## Как рождается кадр

1. `DisplayWatch::read` возвращает экраны, `tidyScreens` убирает зеркальные и битые. На всех остальных одна и та же гирлянда.
2. `layout(ScreenSpec, Look)` раскладывает детали, лампы, корзины отсвета и окна. Окна одного экрана не перекрываются: стык режет готовую картинку, поэтому ни щели, ни двойной тени быть не может.
3. `bake(Layout, …)` один раз готовит уменьшенные и повернутые картинки. PNG одной модели после этого не нужны.
4. `LightEngine::frame(t)` считает яркость ламп и корзин.
5. `Blender::draw` собирает кадр процессором прямо в память окна и возвращает измененный прямоугольник.
6. `Overlay::present` отдает этот прямоугольник Windows через `UpdateLayeredWindowIndirect`.

Direct2D больше нет: в 0.1.x он и так рисовал процессором, а свой сборщик одинаково работает на Mac и Windows, не теряет поверхность и сравнивается побайтно.

Порядок слоев снизу вверх: отсвет, широкая тень, контактная тень, хвоя, тела ламп (ember), ядра (core). Лампа под следующей деталью должна быть закрыта ее хвоей: проще всего умножить спрайт на (1 − альфа деталей, лежащих выше).

Надпись: `addSign` после `bake` добавляет последнее окно (`edge` 0) и 16 ламп, поэтому свет считает ее вместе с ветками. Ядер у этих ламп нет: `LampDraw::core` равен −1. Надпись есть на каждом экране, где виден верхний край. Окно надписи лежит поверх верхней ветки.

Когда активное окно развернуто до верха (`Decision::topUp`), верхняя ветка уезжает под край. Окна Windows стоят на месте, вверх едет картинка внутри них: иначе она попала бы на экран, который стоит выше.

## Что выбрано и что показано

- `settings()` хранит выбор человека. `CalmWatch::shown` дает режим с учетом «Потише на час» и набора, `Host::preview` показывает модель или режим под указателем. Предпросмотр сильнее, как на Mac.
- Все настройки общие для всех экранов, выбора экранов нет. Новый экран получает гирлянду сам. Старые поля `displays` и `displaysOff` в файле настроек не читаются.
- `Command::Show` и `Command::Hide` с `lParam` 1 зажигают и гасят огни волной. Так делает только выключатель в окне.

## Единицы

- `Rect`, `RectF`, координаты ламп: физические пиксели, ось y вниз.
- В `Layout`, `Canvas`: относительно `ScreenSpec::bounds`. В `LampDraw`, `BucketDraw`, `Hover`: относительно окна.
- `Lamp::s`, `Layout::perimeter`, расстояние в `hoverOpacity`: 1/96 дюйма, то есть пиксели, деленные на `scale`. Это pt из версии для Mac, формулы `Blink.swift` переносятся без изменений.
- Цвета BGRA с умноженной альфой. Время `t`: секунды монотонных часов. `hiddenUntil`, `now`, `wakeAt`: секунды Unix.

## Главный цикл

`App` владеет всем и реализует `Host`. Модули друг о друге не знают, просят через `Host`:

- `change(Settings)`: показать сразу, записать через 0,4 с.
- `command(Command)`: команды меню, горячей клавиши, второй копии и тестов.
- После изменения настроек или видимости `App` зовет `Module::updated`.
- Каждое сообщение главного окна проходит `DisplayWatch`, `VisibilityWatch`, `CalmWatch`, `Ui`. Вернул `true`: дальше не идет. Общие сообщения вроде `WM_SETTINGCHANGE`, `WM_DISPLAYCHANGE`, `WM_POWERBROADCAST` не забирать.
- Модуль просит работу сообщением: `msg::Displays` (перечитать экраны), `msg::Visibility` (решить заново), `msg::Calm` (спросить режим еще раз).
- Таймеры только из своего диапазона в `timer`. Кадры идут от одного высокоточного таймера `App`. Когда `Garland::idle` и курсор не важен, он стоит.

Командная строка: `--steady --twinkle --hide --show --settings --exit --reload`, `--background` для автозапуска, `--profile <папка>` для тестов, `--self-test`. Без параметров вторая копия открывает настройки первой. Коды: 0 выполнено, 1 ошибка запуска, 2 самопроверка нашла ошибку, 3 не запущен, 4 нет ответа, 5 неизвестный параметр.

Для тестов: окно класса `Glowrim.Main` с заголовком `Glowrim` (с профилем `Glowrim test <полный путь>`), `msg::Control` и `msg::Query` из `win/host.hpp`. Значения `Command` 1–5 и `Status` 0–2 те же, что в 0.1.x. Модель и режим меняют `SetModel` и `SetMode` с номером в `lParam`, `Freeze` с `lParam` 1 останавливает свет на одном кадре. Остальное тест меняет так: пишет файл настроек в свой профиль и шлет `ReloadSettings`. `msg::TestDisplays` с `wParam` 4 дает один экран 4K при 200%, с 1–3 делит экран на столько частей разного размера, 0 возвращает настоящие; без `--profile` ответ 0 и ничего не меняется. `msg::TestSnow` с `wParam` 0 отдает снег на 4K целиком, с 1 частями, с 2 возвращает выбор программе, с 3 частота снега считает, что кадр стоит `lParam` микросекунд (0 по замеру), тоже только с `--profile`. `Status::SnowSent` это сколько КБ снега ушло в Windows с запуска, `Status::SnowParts` сколько прямоугольников было в последнем кадре, `Status::SnowCost` сколько микросекунд он занял. Мьютекс `Local\Glowrim`.

## Чьи файлы

| Имя | Ветка | Файлы |
|---|---|---|
| base | `win/base` | `CONTRACT.md`, `CMakeLists.txt`, `app.rc.in`, `app.manifest.in`, `llvm-mingw.cmake`, `core/types.hpp`, `win/host.hpp`, `win/app.*`, `win/garland.*`, `win/main.cpp`, `tests/unit/core.cpp` |
| геометрия | `win/geometry` | `core/layout.*`, `core/canvas.*`, `core/models.*`, `core/cover.inc`, `win/art.*`, `assets.py`, `tests/unit/frame.cpp`, `tests/unit/layout*.cpp`, `tests/unit/canvas*.cpp`, `tests/support/raw_art.py`, `tests/support/view.py` |
| свет | `win/light` | `core/light.*`, `core/blend.*`, `tests/unit/light*.cpp`, `tests/unit/blend*.cpp` |
| экраны | `win/displays` | `core/displays.*`, `core/sign.*`, `core/slide.*`, `win/overlay.*`, `tests/unit/sign*.cpp`, `tests/unit/slide*.cpp`, `tests/unit/displays*.cpp` |
| видимость | `win/visibility` | `core/visibility.*`, `win/watch.*`, `tests/unit/visibility*.cpp` |
| настройки | `win/settings` | `core/settings*.*`, `core/calm.*`, `win/store.*`, `win/calm.*`, `tests/unit/calm*.cpp`, `tests/unit/settings*.cpp` |
| интерфейс | `win/ui` | `core/strings.*`, `core/form.*`, `win/ui*.*`, `tests/unit/strings*.cpp` |
| установщик | `win/installer` | `core/update.*`, `win/update.*`, `tests/unit/update*.cpp`, `installer/**`, `README.md`, `NOTICE`, `LICENSE`, `package/license/**`, в корне репозитория `CHANGELOG.md`, `README.md`, `NOTICE` |
| тесты | `win/tests` | `tests/*.ps1`, `tests/*.py`, `tests/*.cs`, `tests/support/test.hpp`, `package/**` кроме `license`, `.github/workflows/windows.yml` |

Новые `.cpp` в `core/`, `win/` и `tests/unit/` CMake находит сам. Каждый файл `tests/unit/<имя>.cpp` это отдельная программа и тест `<имя>`. Заголовок чужого модуля не меняем, просим владельца. Свои заголовки дополнять можно, менять подпись готовых функций только через base. Заглушки помечены `STUB`, после сдачи этой метки в файле быть не должно.

Установщик собирается из готового `Glowrim.exe`, номер версии берет из `CMakeLists.txt`. Шаг в `windows.yml` пишет агент тестов, команды для него дает агент установщика файлом `installer/*.ps1`.

## Сборка

```sh
cmake -S windows -B windows/build/mac && cmake --build windows/build/mac -j2
ctest --test-dir windows/build/mac --output-on-failure
python3 windows/tests/support/raw_art.py windows/build/mac/resources.rc windows/build/art
windows/build/mac/frame_test windows/build/art frame.bgra 1920 1080 1 2 3 5   # ширина высота масштаб модель режим секунда
python3 windows/tests/support/view.py frame.bgra frame.png
cmake -S windows -B windows/build/win -DCMAKE_TOOLCHAIN_FILE="$PWD/windows/llvm-mingw.cmake" && cmake --build windows/build/win -j2
```

Предупреждения считаются ошибками, и в MSVC тоже (`/W4 /WX`). Проверка на Mac не проверяет Windows.
