"""Checks that ambient mode stays within the WO-P7 brightness limit, for every font and theme.

Usage: ambient_test [--all] <watchface.xml>...

Reads the dimmers from the generated XML (each theme's at THEME_AMBIENT_DIM, each font's
ambient_font_dim group), so it checks what ships, and predicts the worst-case brightness
from the measured ink in generate.py (FontConfig.ambient_ink, AMBIENT_COMPLICATION_INK),
with both complications full:

- colorful ambient mode: the time in the theme's colors under both dimmers;
- plain ambient mode: the time in AMBIENT_COLORS under the font's dimmer.

The complications aren't dimmed and keep the theme's colors in both modes. Every case must
be at most AMBIENT_LIMIT. The prediction is only as good as the ink measurements: after
changing a font's size or adding one, measure again (see AGENTS.md, "Ambient brightness").

--all prints every case as "<font>-<theme>-<colorful|plain> <percent>", for
tools/ambient_worst.sh to compare with its screenshots:

  bazel run //watchface:ambient_test -- --all
"""

import sys
import xml.etree.ElementTree as ET

import generate as g


def alpha(color):
    """The opacity of an #AARRGGBB color, from 0 to 1."""
    return int(color[1:3], 16) / 255


def levels(xml_path):
    """{theme id: level} and {font id: level} of the dimmers in a watch face document."""
    root = ET.parse(xml_path).getroot()
    themes = {
        option.get("id"): 1 - alpha(option.get("colors").split()[g.THEME_AMBIENT_DIM])
        for option in root.iter("ColorOption")
    }
    fonts = {}
    for config in root.iter("ListConfiguration"):
        if config.get("id") != "font" or config.get("displayName"):
            continue  # the declaration in UserConfigurations, not the scene
        for option in config.iter("ListOption"):
            level = 1.0
            for group in option.iter("Group"):
                if group.get("name") == "ambient_font_dim":
                    level = 1 - int(group.find("Variant").get("value")) / 255
            fonts[option.get("id")] = level
    return themes, fonts


def check(xml_path, print_all=False):
    """The failures in one document, as messages."""
    themes, fonts = levels(xml_path)
    failures = []
    expected = {i for i, _, _ in g.THEMES}
    if themes.keys() != expected:
        failures.append("themes in the XML %s, in THEMES %s" % (sorted(themes), sorted(expected)))
    expected = {f.resource for f in g.FONTS}
    if fonts.keys() != expected:
        failures.append("fonts in the XML %s, in FONTS %s" % (sorted(fonts), sorted(expected)))
    worst = (0, "")
    for theme_id, _, base in g.THEMES:
        colors = g.theme_colors(base)
        complications = g.complication_value(colors)
        for font in g.FONTS:
            font_level = fonts.get(font.resource, 1.0)
            theme_level = themes.get(theme_id, 1.0)
            for mode, value in (
                ("colorful", font_level * theme_level * g.time_value(font, colors)),
                ("plain", font_level * g.time_value(font, g.AMBIENT_COLORS)),
            ):
                total = value + complications
                if print_all:
                    print("%s-%s-%s %.1f" % (font.resource, theme_id, mode, 100 * total))
                case = "%s, theme %s, %s ambient mode" % (font.resource, theme_id, mode)
                worst = max(worst, (total, case))
                if total > g.AMBIENT_LIMIT:
                    failures.append(
                        "%s: %.1f%% (limit %.0f%%)" % (case, 100 * total, 100 * g.AMBIENT_LIMIT)
                    )
    print("%s: brightest %.1f%% (%s)" % (xml_path, 100 * worst[0], worst[1]))
    return failures


def main():
    args = sys.argv[1:]
    print_all = "--all" in args
    failures = [f for path in args if path != "--all" for f in check(path, print_all)]
    for failure in failures:
        print(failure, file=sys.stderr)
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
