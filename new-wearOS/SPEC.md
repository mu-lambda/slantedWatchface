# Architecture

The goals and design choices are in [README.md](README.md). This file describes how the
code is organized and how the pieces fit together.

## Directory layout

```
new-wearOS/
├── README.md, SPEC.md, AGENTS.md     Design choices, architecture, notes for coding agents
├── MODULE.bazel, MODULE.bazel.lock   Bazel module: dependencies and external repositories
├── .bazelversion                    Pinned Bazel version
├── playstore/                        Play listing: icon, screenshots, text (listing.md),
│                                     release-notes/<version name>.txt
├── tools/git-hooks/pre-commit        Runs bazel test //... before commits that change new-wearOS/
├── tools/android/
│   ├── sdk.bzl                       Module extension: Android build-tools and local SDK
│   ├── wff.bzl                       Rules wff_apk, wff_install, wff_release; macro res_files
│   ├── bundle_module.py              Rearranges a proto-format APK into a bundle module
│   └── play_upload.py                Uploads the signed bundle to Google Play
└── watchface/
    ├── BUILD.bazel                   Generation, packaging, installation, tests
    ├── version.bzl                   VERSION_CODE and VERSION_NAME of the next release
    ├── AndroidManifest.xml           Code-free app declaring WFF version 1
    ├── fonts/*.ttf                   The six fonts of the time, named by resource name, with
    │                                 *.OFL.txt licenses for the fonts added later
    ├── fonts/text/                   TEXT_FONT, the date's and complications' font, and its license
    ├── res/                          Hand-written resources (watch face info, preview, app name)
    ├── generator/generate.py         Writes watchface.xml, its strings and the font icons
    ├── generator/defs.bzl            Rule watchface_resources, which runs the generator
    ├── validate_schema.py            XSD 1.1 validation (the schema test)
    ├── ambient_test.py               Ambient mode within the brightness limit (the ambient test)
    ├── testdata/                     Reference screenshots of the original face, release 1.16
    └── tools/                        Comparison, ambient and screenshot scripts (not part of the build)
```

## Build graph

```
fonts/*.ttf ──► watchface_resources :watchface ──► raw/watchface.xml (upright slots)
                (runs //watchface/generator:generate) raw-v36/watchface.xml (tilted slots)
                                                      values/generated_strings.xml
                                                      drawable/font_icon_<font>.xml (x6)
                                                      font/<font>.ttf (the input fonts)
                                                      help.txt (output group help)
                                                              │ WffResourcesInfo
                                                              ▼
res/** + AndroidManifest.xml ───────────────────────► wff_apk :slanted ──► slanted.apk
                                                              │   └──► wff_install :install (bazel run)
                                                              │
                                                              └──► slanted.aab (output group bundle,
                                                                   filegroup :slanted_bundle, unsigned)
                                                                   ├──► wff_install :install_bundle
                                                                   └──► wff_release :release (bazel run)
                                                                        └──► dist/<package>-<name>-<code>.aab
                                                                             └──► py_binary :upload (bazel run)
:watchface_xml (output group of :watchface) + @wff_spec//:v1 ──► py_test :watchface_schema_test
:watchface_xml + py_library //watchface/generator:generate_lib ──► py_test :ambient_test
```

### External dependencies (MODULE.bazel)

| Repository | What | Source |
|---|---|---|
| `rules_python` | Python 3.12 toolchain for the generator and the test | Bazel Central Registry |
| `@slanted_pypi` | `fonttools` (generator) and `xmlschema` (test) | pip, from `generator/requirements_lock.txt` |
| `@android_build_tools` | `aapt2`, `zipalign`, `apksigner.jar` | build-tools 36.1 download, pinned by SHA-256 |
| `@bundletool` | `bundletool.jar` (needs Java 11 or later) | GitHub release 1.18.3, pinned by SHA-256 |
| `@local_android_sdk` | `android.jar` (platform android-36), `adb`, debug keystore | local SDK, via symlinks |
| `@wff_spec` | Official WFF XSD schemas, filegroups `v1`…`v4` | `google/watchface` at a pinned commit |

### Packaging rules (tools/android/wff.bzl)

- **`wff_apk`** takes a manifest, a map from file to resource path (such as
  `raw/watchface.xml`) in `resources`, and targets in `resource_sets` that provide
  `WffResourcesInfo` (a map from resource path to file). It symlinks every file into a
  staged `res/` tree, then runs
  `aapt2 compile --dir`, `aapt2 link` (against `android.jar`, with SDK and version
  attributes; minSdk 33, targetSdk 36), `zipalign -p 4` and `apksigner sign`. It signs with
  the debug keystore by default. Its output group `bundle` holds the same app as an
  unsigned app bundle: `aapt2 link --proto-format`, then `bundle_module.py` moves the
  manifest to `manifest/` as bundletool expects of a module, then `bundletool
  build-bundle`. Bazel builds the bundle only when it is asked for.
- **`res_files(glob(["res/**"]))`** maps hand-written resources to their path under `res/`.
- **`wff_install`** is a `bazel run` script that runs `adb install -r` and then broadcasts
  `com.google.android.wearable.app.DEBUG_SURFACE set-watchface` to make the face active.
  This works on emulators and debuggable builds. Set `ANDROID_SERIAL` to pick a device.
  With `-- --help` it prints its usage, followed by the text file in its `help` attribute.
  Given a `bundle` instead of an `apk`, it installs the way Google Play does:
  `bundletool build-apks --connected-device` (signed with the debug key), then
  `install-apks`.
- **`wff_release`** is a `bazel run` script that signs the bundle with `jarsigner` (from
  the JDK) using the keystore and alias given on the command line, and verifies the
  signature. jarsigner asks for the passwords. The signed bundle goes to `dist/` in the
  workspace, which git ignores.
- **`:upload`** (in `watchface/BUILD.bazel`) is a `py_binary` running
  `tools/android/play_upload.py` with the package and version from `version.bzl`. It
  uploads the signed bundle from `dist/` through the Google Play Developer API (v3) as a
  service account, and releases it on a track (default `wear:production`, status
  `completed`). It uses only the Python standard library and `openssl`, which signs the
  token request. One run is one Play edit: create, check that Play doesn't have the version
  code yet, upload, check the uploaded version code, set the track's release with the notes
  from `playstore/release-notes/<version name>.txt`, commit. On any error the edit is
  deleted, so nothing changes on Play. `--list-tracks` shows what is on each track,
  `--dry-run` checks the bundle, notes and key offline.

### Generation rule (watchface/generator/defs.bzl)

**`watchface_resources`** runs the generator on a list of fonts. A font's file name is its
resource name (`fonts/bebas_kai.ttf` is `bebas_kai`), so the BUILD file just globs
`fonts/*.ttf`. The rule passes each font and its icon output to the generator, and returns
everything as `WffResourcesInfo`: `raw/watchface.xml`, `raw-v36/watchface.xml`,
`values/generated_strings.xml`, one `drawable/font_icon_<font>.xml` per font, and the fonts
themselves as `font/<font>.ttf`. The output group `watchface_xml` holds the two watch face
documents, for the schema test.

**Two documents, one APK.** The two documents differ only in the complication slots (see
Complications below). Android's resource system picks `raw-v36/watchface.xml` on API 36
(Wear OS 6) and later, and `raw/watchface.xml` on older versions; the WFF runtime loads
the document through it. Both declare WFF version 1.

`--define=WFF_DEFAULTS=id=value,...` is passed to the generator as `--defaults` and changes
the settings' default values. It is meant for screenshots; without it, the generator's
defaults apply. The generator's `settings()` lists every setting with its values and
default, and `help_text()` turns that list into `help.txt`. The BUILD file passes it to
`wff_install`, so `bazel run //watchface:install -- --help` always shows the current
settings.

## The generator (watchface/generator/generate.py)

A single script with no state between runs. Its inputs are the font files plus a few
command-line arguments. Its outputs are `watchface.xml`, `generated_strings.xml` and one
vector drawable per font.

### Tables at the top

- `FONTS`: a `FontConfig` for each font, holding the resource name, display name, size ratio
  and the horizontal squeeze of the hours (one and two digits), minutes and seconds. These
  are the original face's values, except for fonts added later, which are sized to match
  an original font (the ink height of the hours and the average ink width of each
  element), with their two-digit hours then narrowed until the widest hour stays on
  screen. Each resource name must have a file `watchface/fonts/<resource>.ttf`, and the
  reverse; the generator fails otherwise. The fonts are `limelight` (the default),
  `grafik_text` and `bebas_kai` from the original, then `caveat_brush` (sized like the
  original's Sweet Hipster, which it replaces), `rozha_one` (sized like Limelight) and
  `rye` (sized like the original's Fenwick Woodtype, which it replaces).
- `THEMES`: the color schemes, as (id, display name, base color). The ids are `green` (the
  default), `red`, `orange`, `yellow`, `cyan`, `blue` and `magenta` (pastels, made with
  `pastel()`; they keep the ids of the original's full-strength colors they replaced, so
  watches set to those get the pastel), `fuchsia_violet` and `periwinkle`.
  `--define=WFF_TOOLS_THEME=1` appends `TOOLS_THEME` (`tools_green`, the original's pure
  #00FF00), which the measuring tools need to tell the elements apart by color; it is
  never in a release. Neither is `--define="WFF_COMPLICATION_TEXT=top|bottom"`
  (`COMPLICATION_FIXED_TEXT`), which replaces the complications' texts with fixed ones for
  `ambient_worst.sh`. `theme_colors()`
  expands each base color into the five colors of the scheme, as the original did: hours,
  seconds and AM/PM in the base color, minutes in a gray with the base color's
  brightness, and the date in the original's date yellow at that brightness. A base color
  can also be a pair (hours color, minutes color): then the minutes get the second color
  instead of the gray. A triple (hours, minutes, date) sets the date's color too; its
  minutes may be `None` to keep the gray. `pastel(hours,
  date)` makes such a triple with `off_white(hours)`, a near-white tinted with the hours'
  hue, for the minutes. The
  five colors are indexed by `HOURS, MINUTES, SECONDS, THEME_AMBIENT_DIM, DATE`; in the
  XML they are `[CONFIGURATION.theme.N]`. AM/PM uses the hours' color, so its slot holds
  the theme's ambient dimmer instead (WFF v1 allows five colors per option; see Ambient
  below). Ambient mode with plain colors uses `AMBIENT_COLORS` instead.
- `FontConfig.ambient_ink`, `AMBIENT_COMPLICATION_INK` and `AMBIENT_LIMIT`: how much of
  the round screen each element covers at its worst time of day, measured with
  `watchface/tools/ambient_sweep.sh` and `ambient.py`, and the 15% limit they must stay
  within. The dimming aims at `AMBIENT_TARGET` (14.5%), a little below the limit, for what
  the measurements miss.
- `CALIBRATION`: a `Calibration` for each font. These are offsets in canvas pixels for the
  one-digit and two-digit hours (x), the hours (y), the seconds (x) and the minutes (y),
  fitted to screenshots of the original. Fonts the original didn't have have no entry
  (all offsets 0).
- `TEXT_FONT`: the informational font (`watchface/fonts/text/`) for the date, AM/PM and
  the complications; `ROBOTO_CAP_HEIGHT` converts the original's sizes, which were for the
  system font (Roboto), to it, and `DATE_ENLARGE` makes the date larger than the
  original's. `LEGACY_DATE_HEIGHT` keeps the date's baseline where the original had it.
- `COMPLICATION_*`: the slots' defaults, text and icon size, and the margins of the text.

### Pipeline

1. **`Metrics`** loads a font with fontTools. It records the ascent and descent, and for each
   digit its advance and ink bounds. It can also draw a string through a pen (used for the
   icons).
2. **`layout(font, metrics, is24h)`** reproduces the original face's layout math and
   returns a `Layout`. That is one `Text` each for the hours (two digits and one digit),
   minutes, seconds, date and AM/PM. A `Text` holds the pen position on the baseline (`x`,
   `baseline`), font family, size, horizontal scale, color index, and the content, which is
   a WFF source such as `[MINUTE_Z]` or a template with parameters.
3. **`watchface_xml()`** writes the document with the small `Xml` helper, which handles
   indentation and attribute escaping.

### Values that change at runtime: `E`

Positions that depend on the time are `E` values. An `E` pairs a WFF expression string with
its value at the preview time 10:08:32 (`PREVIEW`, which must match the `PREVIEW_TIME`
metadata). Arithmetic on `E` builds both at once and folds constants. The static XML
attributes get the preview value, and a `Transform` with the expression keeps them correct
at runtime.

The ink measurements become expressions like this:

- **`ink_width()`**: the width of a two-digit number is (advance − left bearing) of the tens
  digit plus the right ink edge of the ones digit. Each part is a `lookup()` over the digit,
  `floor(v/10)` or `(v%10)`. If the font kerns digits (`Metrics.kerning`, from GPOS pair
  positioning or the `kern` table), a `by_value()` over the whole number adds the kerning
  of each pair, since the renderer applies it.
- **`ink_height()` / `by_value()`**: the ink height of each possible value (0–59, 0–23 or
  1–12), grouped into runs that differ by at most `TOLERANCE` (1.5 px). The largest group
  becomes the default and the others become nested `cond ? a : b` choices.
- **`lookup()`** returns a single constant when every candidate is within `TOLERANCE`, which
  keeps the XML small.

### Document structure

```
WatchFace 450×450
├── Metadata CLOCK_TYPE, PREVIEW_TIME
├── UserConfigurations
│   ├── ColorConfiguration theme        (18 options × 5 colors, one of them the dimmer)
│   ├── ListConfiguration font          (6 options, each with icon font_icon_<font>)
│   ├── BooleanConfiguration is24h
│   └── BooleanConfiguration colorfulAmbient
└── Scene
    ├── Group "slanted" (angle 20°, pivot at the center)
    │   └── ListConfiguration font → Group <font>
    │       ├── Condition [CONFIGURATION.is24h] == "TRUE" → Group h24 | h12
    │       │   ├── hours: Condition [HOUR_…] > 9 → two-digit | one-digit PartText
    │       │   ├── minutes, seconds (hidden in ambient), date, AM/PM (12h only)
    │       │   ├── Group "ambient_theme_dim" (ambient only): rectangle in
    │       │   │   [CONFIGURATION.theme.3], a translucent black
    │       │   └── Condition [CONFIGURATION.colorfulAmbient] == "FALSE":
    │       │       Group "time_ambient_plain" (alpha 0, AMBIENT variant alpha 255)
    │       │       ├── PartDraw black rectangle covering the canvas
    │       │       └── the same texts in off-white, without seconds
    │       └── Group "ambient_font_dim" (ambient only, heavy fonts): black rectangle
    └── ComplicationSlot × 2: raw/: upright; raw-v36/: angle 20°
        └── Complication SHORT_TEXT → raw/ only: Group "tilted" (angle 20°) → icon, text
```

**Settings in the Scene.** Only the font uses a configuration element in the `Scene`
(`ListConfiguration`). The 24-hour clock and the ambient mode are tested with `Condition`
expressions on `[CONFIGURATION.…]` (`open_condition()`), because configuration elements
can't be nested: the renderer accepts nested ones, but after the first change in the editor
it stops applying changes. The color theme needs no element; colors refer to
`[CONFIGURATION.theme.N]` directly.

**Text.** `emit_text()` writes one `PartText` per `Text`. The box is exactly one line high
(ascent + descent) and starts at the pen position, so its top is `baseline − ascent`. It is
scaled horizontally around its left edge (`pivotX="0"`, `scaleX`). The `x` and `y`
attributes hold the preview values, and `Transform` children hold the expressions when
these vary.

**Ambient.** The colored texts stay visible in ambient mode; only the seconds hide, through
an `AMBIENT` variant on alpha. For plain ambient mode, an overlay group fades in only in
ambient mode. It covers the colored face with a black rectangle and redraws the time in
off-white. Because the overlay draws over the colored face instead of replacing it, the
colored layout appears only once in the XML.

The time is dimmed in ambient mode to keep within Google Play's limit (WO-P7: an average
pixel value of at most 15%, white counting as 100%). Dimming is a black rectangle drawn
over the time, so the colors keep their hue. There are two:

- `ambient_theme_dim`, between the colored time and the plain overlay, so it only affects
  colorful mode. Its color is the theme's `THEME_AMBIENT_DIM` entry, a black whose alpha
  `theme_ambient_level()` computes for the theme; WFF can't vary a `Variant`'s value with
  the settings, but it can vary a color.
- `ambient_font_dim`, over the font's whole time, so it affects both modes. Its alpha is a
  constant from `font_ambient_level()`, and fonts that need no dimming don't get one.

Both levels come from the same estimate: the worst-case brightness is the sum, over hours
(with AM/PM), minutes and date, of the element's `ambient_ink` times its color's value
(the mean of R, G and B), plus the complications in their theme colors. The font level
makes the plain colors fit with complications in the brightest theme. The theme level then
makes the theme's colors fit for every font at that font's level. The complications
themselves are not dimmed.

**Complications.** `ComplicationSlot` must be a direct child of `Scene`, and its geometry is
static. So the slots can't be inside the tilted group or depend on the font. For each font,
`complication_area()` computes the original's area for the larger-date layout: from below
the date to halfway between the hours' baseline and the bottom edge, and from the minutes
to the right edge. The generator then keeps only the part that every font has in common.
That part is split into `COMPLICATION_SLOTS` rows. The center of each row is rotated about
the canvas center by `ANGLE`, and the slot is centered there. How the tilt is done
depends on the document (`tilted_slots` in `emit_complications()`):

- `raw-v36/watchface.xml` (Wear OS 6 and later) rotates the slot itself by `ANGLE`. The
  editor outlines it as a tilted rectangle.
- `raw/watchface.xml` (Wear OS 4 and 5) keeps the slot upright and rotates its content
  with a `Group` inside the `Complication`. These editors draw a rotated slot's outline in
  the wrong place and don't offer the bottom slot at all, so here the outlines are upright
  rectangles around the tilted content.

Each slot accepts `SHORT_TEXT` and starts with a system provider
(`COMPLICATION_DEFAULTS`). It shows the monochrome icon, tinted in the minutes' color, then
`TEXT TITLE` in the hours' color, in `TEXT_FONT`. The text box starts where the icon's
box ends and stops `COMPLICATION_EDGE_MARGIN` before the round screen edge crosses the
middle of the row; the text ends in an ellipsis
when it is too long.

**The date** is centered (`align="CENTER"`) in a box from the minutes' left edge to the
screen's edge at the date's row, computed for the preview time. The box doesn't depend on
the time, so the date doesn't move when the minutes change.

**Strings and icons.** `strings_xml()` writes all setting labels and option names.
`font_icon_xml()` draws "12" in each font, squeezed like the hours, as a white-filled
vector path centered in a square viewport.

### WFF renderer behavior to know about

Seen on Wear OS 5. The schema allows all of these, but the renderer behaves differently:

- Custom fonts with a fractional `size` (even `139.0`) are drawn at a small default size, so
  the generator rounds font sizes to whole numbers.
- `[AMPM_STRING_ENG]` and `[AMPM_STRING_SHORT]` render empty; `[AMPM_STRING]` works.
- `pivotX` and `pivotY` are fractions of the element's size (0..1), not pixels.
- Configuration elements nested inside another configuration's option render correctly at
  first, but the renderer stops applying changes from the editor after the first one. The
  documentation says they can't be nested; the schema doesn't enforce it.
- The Wear OS 5 editor ignores a `ComplicationSlot`'s `angle` (and pivot) when it draws the
  slot outlines and hit areas, so rotated slots appear in the wrong place. The Wear OS 6
  editor handles them correctly.

## Verification

- **Schema:** `//watchface:watchface_schema_test` validates the generated XML against the
  WFF version 1 XSD with `xmlschema` (XSD 1.1). It prints the first 20 errors.
- **Ambient brightness:** `//watchface:ambient_test` reads the dimmers from the generated
  XML (each theme's and each font's) and predicts every font in every theme, in colorful
  and plain ambient mode, with both complications full, from the measured ink in the
  generator (`generate_lib`, the generator as a module). Each must be at most
  `AMBIENT_LIMIT`; it prints the brightest case (`--all` prints every case). It is only
  as good as the ink measurements, which need the emulator (see AGENTS.md);
  `watchface/tools/ambient_worst.sh` checks the prediction against screenshots.
- **Pre-commit hook:** `tools/git-hooks/pre-commit` runs `bazel test //...` before every
  commit that changes something in `new-wearOS/`, on the working tree. Enable it once per
  clone with `git config core.hooksPath new-wearOS/tools/git-hooks` (from the repository's
  root); `git commit --no-verify` skips it.
- **Look:** `watchface/tools/` (see its README) puts the original 1.16 APK on a Wear OS 3
  emulator and this face on a Wear OS 5 emulator in the same settings. It sets both clocks,
  screenshots both, and measures each element's bounding box in the untilted frame.
  `offsets.py` prints the differences, which is how `CALIBRATION` was fitted (at 04:59,
  10:08, 12:20 and 23:59). `testdata/` keeps two reference screenshots of the original.

## Common changes

- **Add a font:** put the TTF in `watchface/fonts/<resource>.ttf`, with its license next
  to it, and add a `FontConfig` to `FONTS` in the generator. A font the original had gets
  its scale factors from the original and a `Calibration` entry fitted with the
  comparison tools. A new font is sized to match an existing one, its two-digit hours
  narrowed until the widest hour's ink starts at least about 5 px from the left edge
  (as Limelight's "20" does), and checked by eye on the emulator at one-digit and wide
  times. Measure its `ambient_ink` (AGENTS.md), and
  check that `complication_area()` for the new font doesn't shrink the shared
  complication area too much.
- **Remove a font:** delete its `FontConfig`, its `CALIBRATION` entry and its TTF. Users
  who had it selected get the default font after the update; their other settings stay.
- **Add a theme:** append to `THEMES`, with one base color, an (hours, minutes) pair, an
  (hours, minutes, date) triple or `pastel(hours, date)`; the five colors and the
  ambient dimming are derived.
- **Add a setting:** declare it in `UserConfigurations` and add it to `settings()` (which
  makes it work with `WFF_DEFAULTS` and lists it in `--help`). Then branch on it in `Scene`
  and add its label to `strings_xml()`. Every option of a setting that wraps the time
  multiplies that part of the XML.
- **Release:** raise `VERSION_CODE` (and `VERSION_NAME` if the face changed) in
  `watchface/version.bzl`, and note the uploaded code in its docstring. Write the release
  notes to `playstore/release-notes/<version name>.txt` (at most 500 characters). Check the
  bundle with `bazel run //watchface:install_bundle`, then sign it with
  `bazel run //watchface:release -- --keystore <upload keystore> --alias <alias>` and
  upload it with `bazel run //watchface:upload -- --key <service account key>` (or set
  `PLAY_SERVICE_ACCOUNT_KEY`). With `--status draft`, the release waits in Play Console
  instead of going to review.
- **Set up uploading** (once): in Google Cloud, pick or create a project, enable the
  "Google Play Android Developer API", create a service account and download a JSON key
  for it. Keep the key outside the repository. In Play Console, under Users and
  permissions, invite the service account's email address and give it, for this app,
  permission to release to production and to testing tracks.
