# Slanted! for the Watch Face Format

Slanted! rebuilt as a [Watch Face Format](https://developer.android.com/training/wearables/wff)
(WFF) watch face. Google Play requires WFF for watch faces since January 2026, and Wear OS 5
and later no longer run watch faces that contain code, so the original face (last release
1.16) cannot be updated as it is. This directory is self-contained: it shares no code, build
files or resources with the original, so the original can be retired without touching it.

How the code is organized is described in [SPEC.md](SPEC.md).

## Goals

- **Look like the original.** Big tilted hours, smaller minutes and seconds beside them, and
  the date below. Each font keeps the proportions and squeeze it had in the original. The
  layout is checked against screenshots of release 1.16 and matches it to within a few pixels
  for every font.
- **No code on the watch.** The APK contains only resources (`android:hasCode="false"`). The
  system's WFF renderer draws the face, and the system's editor handles the settings, so
  there is no settings activity and no companion app.
- **Run on as many watches as possible.** The face uses WFF version 1 and needs Wear OS 4
  (API 33) or later. It targets API 36 (Wear OS 6), the newest level it is tested on;
  Google Play requires at least API 35 for Wear OS updates.
- **Builds that are reproducible and checked.** Bazel builds the face from source. Every
  build checks the generated face against Google's official WFF schema.

## Design choices

**The face description is generated, not written by hand.** The original measured the text
it was about to draw (`Paint.getTextBounds()`) and placed everything relative to that. For
example, the minutes start just right of the hours' ink, which is narrower for "11" than for
"10". WFF can't measure text. So a Python generator reads the glyph metrics from the font
files at build time and writes these measurements into `watchface.xml` as lookup
expressions over the current hour, minute and second. Six fonts, 24h/12h and ambient
variants add up to about 155 KB of XML that nobody has to maintain by hand. The widths
include the font's kerning between digits, because the watch's renderer applies it.
(Without it, Sweet Hipster's "11" and "21" ran into the minutes: it kerned every pair of
digits except those ending in "1".)

**Ambient mode within Google Play's brightness limit.** Play requires an ambient mode
that lights at most 15% of the screen on average, at every time of day (WO-P7). The
original drew ambient mode in white or in the full theme colors, which reaches 20–42%. The
WFF face:

- draws plain ambient mode in a warm off-white (`#A39F96`, the hours darker at `#827F78`)
  instead of white;
- dims the themes in colorful ambient mode, the brightest (yellow) to about 60%;
- dims heavy fonts in both ambient modes: Caveat Brush to 90%, Bebas Kai and Rozha One
  slightly.

The generator computes the dimming from how much of the screen each font's digits cover at
their worst time of day, which was measured on the emulator. It counts against the round
screen, which is stricter than the square image Play may use.

**Measured corrections per font.** Even with the same metrics, the WFF renderer places scaled
text a few pixels differently than Android's canvas did, and the difference depends on the
font. A small table of offsets per font, fitted to screenshots of the original, absorbs this
(see `Calibration` in the generator and the scripts in `watchface/tools/`).

**One layout instead of the original's several.** The original could tilt the face either
way (left or right wrist), had a small and a larger date, and rearranged up to three
complications depending on how many were filled. In WFF, complication slots have fixed
positions: they cannot sit inside a setting or a rotated group, and the face can't tell
which slots are empty. A layout that changes would therefore leave slots in the wrong
place. The face uses one layout that the slots fit:

- tilted for the left wrist,
- always the larger date,
- two complication slots below the date, tilted with the face, at a position that fits
  every font.

**Nothing moves unless its own content changes.** The date is centered in its row, between
the hours and the screen's edge, at a fixed place; centered under the minutes and seconds,
it would shift whenever the minutes change width. The complications have fixed places too.
Only the seconds and AM/PM follow the minutes' width.

**Settings use the system editor.** The settings are:
- a color theme, from nine:
  - seven pastel colors (green, red, orange, yellow, cyan, blue and magenta) for the hours
    and seconds, with minutes in an off-white tinted with the same hue and a pastel date
    that suits the theme (pastel yellow for green, cyan and blue);
  - two themes with colors of their own: fuchsia and violet (light fuchsia hours and
    seconds, lilac minutes, pale pink date) and periwinkle (slate blue hours and seconds,
    pale periwinkle minutes and a periwinkle date).

  The original's full-strength colors (and white and light gray) were dropped in 2.3:
  next to the pastels they looked harsh, and in ambient mode they had to be dimmed the
  most. A watch set to one of them gets the pastel of the same color;
- the font, from six, each shown with a "12" icon drawn in that font: Limelight, Grafik
  Text and Bebas Kai from the original face, and three fonts under the SIL Open Font
  License, each sized to match an original font. Caveat Brush (brush lettering) and Rye
  (a Western wood type) replace the original's Sweet Hipster and Fenwick Woodtype, whose
  licenses don't allow publishing them; Rozha One (a high-contrast display serif) is a
  companion to Limelight;
- 24-hour clock;
- colorful or plain off-white ambient mode;
- the two complication slots.

The original also let you pick the color of each element separately; WFF's editor
offers themes instead.

**Two fonts: a decorative one and an informational one.** The time uses the font the
user picks. Everything else (the date, AM/PM and the complications) uses one plain
condensed font, Fira Sans Condensed, under the SIL Open Font License. The original used the
watch's system font there, whose metrics can't be read at build time. A bundled font can be
measured, and it looks the same on every watch. It must have the letters of the weekday
names, and of complication texts, in every language the face is used in: Fira Sans
Condensed covers Latin (all European languages), Greek and Cyrillic, including Ukrainian
and Belarusian. A condensed font also fits more text into the complications. Sizes follow
the original's: Fira's capitals are as tall as Roboto's were at the original's size, and
the date's are 15% taller than that.

**Large complications.** The complication text is 28 px, and the icon 40 px, so they read
from a distance. The text starts right after the icon's box and runs to 7 px before the
screen's edge. That fits a five-digit step count
("12,345 Steps") in the top slot and a 12-hour time ("10:30 PM") in the bottom one, which
is narrower because the round edge cuts into it. The steps are on top by default, the
battery below.

**Bazel with small custom rules.** A resource-only APK doesn't fit the general Android rules,
which always add compiled code. A few short Starlark rules call `aapt2`, `zipalign`,
`apksigner` and `bundletool` directly. Build-tools and bundletool are downloaded at pinned
versions, so only `android.jar`, `adb` and the debug keystore come from the local Android
SDK.

**Released as an app bundle, signed outside the build.** The Play listing has always
received app bundles, so it uses Play App Signing: Google signs what users install, and
uploads are signed with the maintainer's upload key. The build makes an unsigned bundle,
and a separate `bazel run` step signs it, asking for the passwords. That way neither the
key nor its password ever gets into a BUILD file or Bazel's cache.

**Uploaded by a script, as a service account.** Another `bazel run` step uploads the signed
bundle through the Google Play Developer API and releases it on the Wear OS production
track, with release notes kept next to the listing. It authenticates with a service
account key that stays outside the repository, and needs only the Python standard library
and `openssl`, so it adds no dependencies. Everything happens in one Play edit, which
takes effect only when the whole upload succeeds.

**Same package name, higher version code.** The APK keeps the original's package name
(`de.mulambda.slantedWatchface`) so that it updates the existing Play listing. Its version
codes start at 1000, above every original release. The version of the next release is
kept in `watchface/version.bzl`.

## Known limitations

- Right-wrist users get the left-wrist tilt.
- Text that is too long for a complication slot ends in "…", especially in the bottom slot,
  because that row runs into the round edge of the screen (for example "1,234 kcal").
- The Wear OS 3 and later steps provider sends no icon, only the title "Steps"; the face
  can't add one, because WFF doesn't tell the face which provider fills a slot.
- With plain off-white ambient mode, the complications keep their theme colors.
- On Wear OS 4 and 5, the editor outlines the complication slots with upright rectangles
  around the tilted content, because its editor can't show tilted slots. Wear OS 6 and
  later get tilted outlines: the APK carries a second copy of the face for them
  (`raw-v36`), which differs only in the slots.

## Building

Install [Bazelisk](https://github.com/bazelbuild/bazelisk) and the Android SDK (found via
`$ANDROID_HOME`, or `~/Library/Android/sdk`), then, in this directory:

```shell
bazel build //watchface:slanted                 # bazel-bin/watchface/slanted.apk
bazel test //...                                # the official WFF schema, ambient brightness
bazel run //watchface:install                   # install on a connected watch/emulator and select it
```

To run the tests before every commit, enable the pre-commit hook once, from the
repository's root: `git config core.hooksPath new-wearOS/tools/git-hooks`.

To try other settings without the watch's editor, override their defaults at build time,
for example
`bazel run //watchface:install --define=WFF_DEFAULTS=font=bebas_kai,is24h=FALSE`.
`bazel run //watchface:install -- --help` lists all settings and their values.

The scripts in `watchface/tools/` compare the face with the original on two emulators.
