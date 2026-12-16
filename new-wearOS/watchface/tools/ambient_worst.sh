#!/bin/sh
# Ambient-mode screenshots of the worst cases, checked against Google Play's 15% limit
# (WO-P7) and compared with the prediction of //watchface:ambient_test.
#
#   watchface/tools/ambient_worst.sh <outdir>
#
# Run from new-wearOS/ with one emulator connected (or ANDROID_SERIAL set); needs adb root.
# Use the large or the small round Wear OS 5 emulator: the Wear OS 4 emulator shows its own
# face in ambient mode.
#
# For each font at its brightest time (below), in each theme of $THEMES (default: yellow and
# magenta, the brightest) and in both ambient modes, installs the face with both
# complications full: icons from the notification count and battery providers, and the
# fixed texts "12,345 Steps" and "10:30 PM" (WFF_COMPLICATION_TEXT). Takes the screenshot
# in ambient mode, named <font>-<theme>-<colorful|plain>.png, and prints its brightness
# next to the prediction. Exits with status 1 if a shot is over 15% or doesn't show the
# face. $FONTS limits the fonts. About 15 seconds per shot, so 6 minutes with the defaults.
# Reinstalls the default build at the end.
set -u
out=$1
mkdir -p "$out"
tools=$(dirname "$0")

# Each font's brightest time (12- or 24-hour clock and HHMM) on Wednesday, October 28,
# 2026, from `ambient.py ink` on a sweep by ambient_sweep.sh. Update these after measuring
# a font's ink again.
brightest() {
    case $1 in
    limelight) echo FALSE 1000 ;;
    grafik_text) echo FALSE 0800 ;;
    bebas_kai) echo TRUE 2020 ;;
    caveat_brush) echo TRUE 2020 ;;
    rozha_one) echo TRUE 2020 ;;
    rye) echo TRUE 2020 ;;
    *) echo "no brightest time for $1" >&2; exit 1 ;;
    esac
}

cleanup() {
    adb shell settings put global auto_time 1
    adb shell dumpsys battery reset
}
adb root >/dev/null
sleep 2
trap cleanup EXIT
adb shell settings put global auto_time 0
# Hide the charging indicator, which the emulator draws over the bottom complication.
adb shell dumpsys battery unplug
failed=0
for font in ${FONTS:-limelight grafik_text bebas_kai caveat_brush rozha_one rye}; do
    times=$(brightest $font) || exit 1
    set -- $times
    h24=$1
    hm=$2
    for theme in ${THEMES:-yellow magenta}; do
        for mode in colorful plain; do
            if [ $mode = colorful ]; then colorful=TRUE; else colorful=FALSE; fi
            shot="$out/$font-$theme-$mode.png"
            adb uninstall de.mulambda.slantedWatchface >/dev/null 2>&1 </dev/null
            bazel run //watchface:install \
                "--define=WFF_DEFAULTS=font=$font,is24h=$h24,theme=$theme,colorfulAmbient=$colorful" \
                --define=WFF_COMPLICATIONS=UNREAD_NOTIFICATION_COUNT,WATCH_BATTERY \
                "--define=WFF_COMPLICATION_TEXT=12,345 Steps|10:30 PM" \
                >/dev/null 2>&1 </dev/null || { echo "install failed: $font $theme" >&2; exit 1; }
            # Back to the face (Back alternates with the app list), then into ambient mode.
            adb shell input keyevent KEYCODE_WAKEUP </dev/null
            sleep 2
            adb shell am start -a android.intent.action.MAIN -c android.intent.category.HOME \
                >/dev/null 2>&1 </dev/null
            sleep 2
            adb shell input keyevent KEYCODE_SLEEP </dev/null
            sleep 3
            adb shell "date 1028${hm}2026.00 >/dev/null; am broadcast -a android.intent.action.TIME_SET >/dev/null" </dev/null
            sleep 3
            adb exec-out screencap -p >"$shot" </dev/null
            if ! adb shell dumpsys activity activities </dev/null |
                grep -m1 topResumedActivity | grep -q sysui; then
                echo "not on the face: $shot" >&2
                failed=1
            fi
        done
    done
    echo "done: $font" >&2
done
adb uninstall de.mulambda.slantedWatchface >/dev/null 2>&1
bazel run //watchface:install >/dev/null 2>&1 </dev/null

bazel run //watchface:ambient_test -- --all 2>/dev/null |
    grep -E '^[a-z_]+-[a-z_]+-(colorful|plain) ' | sort -u >"$out/predicted.txt"
python3 -I "$tools/ambient.py" check "$out"/*-*-*.png >"$out/measured.txt" || failed=1
awk 'NR == FNR { predicted[$1] = $2; next }
     { name = $2; sub(/\.png$/, "", name); print $0 "  (predicted " predicted[name] "%)" }' \
    "$out/predicted.txt" "$out/measured.txt"
exit $failed
