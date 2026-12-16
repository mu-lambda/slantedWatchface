# Measurement tools

Scripts used to check the WFF face against the legacy 1.16 face pixel by pixel, and to
measure its ambient brightness. They drive emulators over adb and need ImageMagick
(`magick`); see the docstring of each script.

- `compare.py`: puts both faces into the same settings (legacy through its settings
  screens, WFF by reinstalling with `--define=WFF_DEFAULTS=...`), optionally sets both
  clocks, and screenshots both side by side.
- `measure_flat.sh`: bounding boxes of hours, minutes, seconds and date in the face's own
  (untilted) frame, for screenshots in the original's pure green: the original's default,
  and `tools_green` on the WFF face (`compare.py` and `ambient_sweep.sh` build it with
  `--define=WFF_TOOLS_THEME=1`).
- `offsets.py`: WFF-minus-legacy differences of those boxes for pairs from `compare.py`.

Ambient brightness (Google Play's 15% limit, WO-P7), on the WFF face alone:

- `ambient_sweep.sh`: ambient screenshots of given fonts through a whole day.
- `ambient.py ink`: from those, how much of the screen each element covers at its worst,
  for `FontConfig.ambient_ink`, and each font's brightest time; `ambient.py check`: the
  brightness of any screenshot.
- `ambient_worst.sh`: screenshots of the worst cases (each font at its brightest time, the
  brightest themes, both modes, both complications full), checked against the limit and
  compared with `//watchface:ambient_test`'s prediction.

Play Store assets:

- `store_screenshots.sh`: the listing's screenshots at 10:08, in several settings and both
  ambient modes (see `playstore/listing.md`).
- `feature_graphic.sh`: the listing's feature graphic, from two of those screenshots.

Example:

    CLOCKS=100832,235959 python3 -I watchface/tools/compare.py default grafik_text
    python3 -I watchface/tools/offsets.py $TMPDIR/slanted-compare/*_wff.png
