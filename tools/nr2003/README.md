# Конвертер трасс NR2003 → DKRally

`node tools/nr2003/convert.js <путь к .dat> [папка результата]`

Папка результата по умолчанию выводится из имени архива
(`neva_ring.dat` → `assets/tracks/neva_ring/`). Примеры:

```
node tools/nr2003/convert.js neva_ring/neva_ring.dat
node tools/nr2003/convert.js nurburg/nurburg.dat assets/tracks/nurburgring_nordschleife
```

Результат:

| Файл | Содержание |
| --- | --- |
| `track.json` | Реальная геометрия из `<track>.ptf`: центрлайн, текстурированные квады полотна/обочин/поребриков/стен (X/F/W-сечения), расстановки объектов TSO, флаги текстур |
| `objects.json` | Модели 3DO с вершинами, UV и индексами |
| `textures/*.png` | Декодированные текстуры MIP |

Сцены `scenes/tracks/neva_ring.tscn` и
`scenes/tracks/nurburgring_nordschleife.tscn` используют общий загрузчик
`scripts/tracks/nr2003_track.gd`, который читает эти данные и строит трассу
при загрузке; тонкие скрипты задают папку данных, ширину дороги и окружение.

## Сконвертированные трассы

| Трасса | `.dat` | Сегменты | Длина | Квады | Модели 3DO | Расстановки TSO | Текстуры |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Невское кольцо (Neva Ring v4.0) | `neva_ring.dat` | 221 | 2616 м по хордам (2.671 км по дугам) | 2514 | 49 (10 609 △) | 449 | 118 PNG |
| Нюрбургринг Нордшляйфе | `nurburg.dat` | 849 | 22 710 м по хордам (22.77 км) | 5949 | 240 (18 352 △) | 918 | 209 PNG |

## Форматы, которые понимает конвертер

* **`.dat`** — архив Papyrus: заголовок v2, таблица записей, сжатие PKWARE DCL
  (implode/explode) для части файлов (`dcl.js`, таблицы Хаффмана в `dcl_tables.js`).
* **`.ptf` / `.3do`** — архивы PersistentObject Papyrus: объекты с `id`,
  `class_id`, строковым именем класса, версиями и массивами (`archive.js`):
  `TrackDescriptor` (версии 6 и 8), `SegmentDescriptor` (1 и 2),
  `X/F/W_SectionDescriptor` (разные версии полей float/double),
  `TrackDetailDescriptor`, `TSOReferenceDescriptor`, `ShapeDescriptor`,
  `PlainVertexListDescriptor`, `TriList/TriStripDescriptor` и др.
* **`.mip`** — контейнер `BMAP`/`BMHD`/`ATAD` (`PAMB`/`DHMB`/`ATAD` в
  little-endian). Уровни сжаты **DXT1/BC1**: 8 байт на блок 4×4, два цвета
  RGB565 + 2-битные селекторы; размеры в BMHD — `width*256`, `height*128`.
  Для части текстур (деревья, сетки) включён 1-битный альфа-канал DXT1.
  `mip.js` декодирует базовый уровень в PNG без внешних зависимостей.

Координаты: NR2003 — Z вверх, +Y на север; Godot — Y вверх, −Z на север.
Конвертер переводит `(x, y, z) → (x, z, −y)`; рыскание вокруг Z становится
`rotation.y` в Godot. Высоты берутся из X-сечений PTF и записываются в
`track.json` как `heights` (старт/финиш каждого сегмента): у Нордшляйфе это
реальные 334–627 м над уровнем моря, поэтому спавн, коллизии, стены и
стартовая арка ставятся на соответствующую высоту, а рельеф Айфеля в
`nurburgring_nordschleife.gd` повторяет эти высоты сглаженной сеткой.

## Известные ограничения

* Часть моделей 3DO, упомянутых в PTF, отсутствует в `.dat`: у Neva Ring —
  `cone`, `c_light_l`, `ambulance_car`, `car1..3`; у Nordschleife —
  `vc_light`, `truck_led`, `cone`. Их расстановки пропускаются.
* 4 текстуры Neva Ring используют устаревший RLE/палеточный формат, а не DXT1
  (`trackmat_wiref_l`, `tree18`, `mid_trees03`, `flag_checkered`). Для них
  создаётся однотонная PNG-аппроксимация.
* 4 текстуры Nordschleife (`series_flagger`, `flag_checkered`, `stopgo`,
  `flag_red`) отсутствуют в архиве — это стандартные флаги NR2003; для мешей
  с ними используется запасной серый материал.
* `hor.3do` (панорамный билборд 820 м у Neva Ring) не ставится: в игре есть
  процедурное небо. Горизонтные объекты Nordschleife (`inhoriz*`, `land*`)
  сохраняются — это реальные элементы ландшафта трассы.
