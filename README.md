# FM

Файловый менеджер для «Вектора-06Ц» под МикроДОС T-72 и RDS 3.10, один FM.COM
на обе системы. Повторяет CO (С. М. Шишатский, 1993), написан заново. Устройство
и решения -- [docs/fm-design.md](docs/fm-design.md), справка -- [doc/FM.HLP.txt](doc/FM.HLP.txt).

## Сборка

    python3 build.py

Получаются файлы поставки out/FM.COM, FM.OVL, FM.HLP, FM.MNU, FM.EXT, FM.SCR
и дискета out/fm.fdd с ними. С дискеты FM ставит себя на C: при первом
запуске, «FM D:» -- на второй квазидиск, «FM /N» -- без блиттера ComboLite.

## Проверка

    python3 stand/check.py            # все сценарии под T-72 и RDS
    python3 stand/check.py --blit     # то же с блиттером ComboLite

Стенд гоняет FM в эмуляторе v06x (github.com/svofski/vector06sdl) без окна.
Путь к нему: V06X_SRC (каталог исходников со сборкой в build/), либо
V06X и V06X_BLIT -- сами программы. Сборка с блиттером ComboLite -- отдельная
ветка v06x.

## Что где

- src/ -- исходники: ядро core.asm, слой ОС os-*.asm, драйверы экрана scr-*.asm,
  накладки ov*.asm;
- stand/ -- стенд и сценарии;
- tools/ -- ассемблер asm8080.py, образы дискет и квазидиска (cpmimg, kdimg,
  mkhdd), шрифт (mkfont);
- base/ -- системы для стенда: сборки T-72 (base/t72), RDS 3.10, образы
  квазидиска и дискеты с T-72;
- doc/ -- справка, меню и привязки по расширениям (FM.HLP, FM.MNU, FM.EXT);
- scr/ -- заставка FM.SCR;
- probe/ -- первые пробы (раздел 7 схемы).
