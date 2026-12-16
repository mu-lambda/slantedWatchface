"""Rule that runs the generator and hands its output to wff_apk as resources."""

load("//tools/android:wff.bzl", "WffResourcesInfo")

def _watchface_resources_impl(ctx):
    name = ctx.label.name
    watchface = ctx.actions.declare_file(name + "/watchface.xml")
    watchface_v36 = ctx.actions.declare_file(name + "/watchface_v36.xml")
    strings = ctx.actions.declare_file(name + "/generated_strings.xml")
    help = ctx.actions.declare_file(name + "/help.txt")
    resources = {
        "raw/watchface.xml": watchface,
        # Android picks this one on API 36 (Wear OS 6) and later.
        "raw-v36/watchface.xml": watchface_v36,
        "values/generated_strings.xml": strings,
    }

    args = ctx.actions.args()
    args.add("--watchface_out", watchface)
    args.add("--watchface_tilted_slots_out", watchface_v36)
    args.add("--strings_out", strings)
    args.add("--help_out", help)
    for font in ctx.files.fonts:
        # The file name is the font's resource name, which the generator's FONTS refers to.
        resource = font.basename.removesuffix(".ttf")
        icon = ctx.actions.declare_file("%s/font_icon_%s.xml" % (name, resource))
        args.add("--font", "%s=%s" % (resource, font.path))
        args.add("--icon_out", "%s=%s" % (resource, icon.path))
        resources["font/%s.ttf" % resource] = font
        resources["drawable/font_icon_%s.xml" % resource] = icon
    text_font = ctx.file.text_font
    text_resource = text_font.basename.removesuffix(".ttf")
    args.add("--text_font", "%s=%s" % (text_resource, text_font.path))
    resources["font/%s.ttf" % text_resource] = text_font
    args.add("--defaults", ctx.var.get("WFF_DEFAULTS", ""))
    args.add("--complications", ctx.var.get("WFF_COMPLICATIONS", ""))
    args.add("--tools_theme", ctx.var.get("WFF_TOOLS_THEME", ""))
    args.add("--complication_text", ctx.var.get("WFF_COMPLICATION_TEXT", ""))

    inputs = ctx.files.fonts + [text_font]
    generated = [f for f in resources.values() if f not in inputs] + [help]
    ctx.actions.run(
        executable = ctx.attr._generator[DefaultInfo].files_to_run,
        arguments = [args],
        inputs = inputs,
        outputs = generated,
        mnemonic = "WffGenerate",
        progress_message = "Generating watch face %{label}",
    )
    return [
        DefaultInfo(files = depset(generated)),
        OutputGroupInfo(
            watchface_xml = depset([watchface, watchface_v36]),
            help = depset([help]),
        ),
        WffResourcesInfo(resources = resources),
    ]

watchface_resources = rule(
    implementation = _watchface_resources_impl,
    doc = """Generates watchface.xml, its strings and the font icons.

The time uses the fonts the user picks from (`fonts`); everything else uses `text_font`.

There are two watch face documents: raw/watchface.xml with upright complication slots,
and raw-v36/watchface.xml with rotated ones, which Android picks on Wear OS 6 and later.
Provides them, together with the fonts, as WffResourcesInfo for wff_apk. The output
group `watchface_xml` holds both documents, and `help` a text file that explains
WFF_DEFAULTS and lists every setting with its values (for wff_install's `help`).

`--define=WFF_DEFAULTS=id=value,...` overrides the default values of the user settings,
and `--define=WFF_COMPLICATIONS=top,bottom` the complications' default providers (system
provider names, such as UNREAD_NOTIFICATION_COUNT). `--define=WFF_TOOLS_THEME=1` adds the
theme `tools_green` (pure #00FF00) that the measuring tools in watchface/tools need, and
`--define="WFF_COMPLICATION_TEXT=top|bottom"` replaces the complications' texts with fixed
ones, for measuring the worst case.
""",
    attrs = {
        "fonts": attr.label_list(
            allow_files = [".ttf"],
            mandatory = True,
            doc = "Font files named <resource>.ttf. Must match FONTS in generate.py.",
        ),
        "text_font": attr.label(
            allow_single_file = [".ttf"],
            mandatory = True,
            doc = "The font of the date, AM/PM and complications, named TEXT_FONT.ttf.",
        ),
        "_generator": attr.label(
            default = "//watchface/generator:generate",
            executable = True,
            cfg = "exec",
        ),
    },
)
