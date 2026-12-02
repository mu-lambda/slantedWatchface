#!/bin/sh
# Play Store feature graphic (1024x500, PNG without alpha) from two of the listing's
# screenshots: the name in Limelight with the face's slant, a subtitle, and two round faces.
#
#   watchface/tools/feature_graphic.sh [left screenshot] [right screenshot]
#
# Run from new-wearOS/ after store_screenshots.sh; the screenshots are names in
# playstore/screenshots/ without .png. Writes playstore/feature-graphic.png. Needs magick.
set -eu
left=${1:-1_limelight_green}
right=${2:-2_caveat_brush_orange_12h}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
font=watchface/fonts/limelight.ttf
face() {  # screenshot output: a 300 px round face with a thin gray rim
  magick "playstore/screenshots/$1.png" -filter Lanczos -resize 300x300 \
    \( -size 300x300 xc:black -fill white -draw "circle 149.5,149.5 149.5,1" \) \
    -alpha off -compose CopyOpacity -composite \
    \( -size 300x300 xc:none -fill none -stroke '#3A3A3A' -strokewidth 3 \
       -draw "circle 149.5,149.5 149.5,2" \) -compose Over -composite "$2"
}
face "$left" "$tmp/a.png"
face "$right" "$tmp/b.png"
magick -size 1024x500 xc:black \
  -font "$font" -pointsize 80 -fill '#00FF00' -annotate -20x-20+28+318 'Slanted!' \
  -font "$font" -pointsize 21 -fill '#CCCCCC' -annotate -20x-20+52+384 'Display fonts · color themes' \
  "$tmp/a.png" -geometry +380+100 -composite "$tmp/b.png" -geometry +700+100 -composite \
  -alpha off -depth 8 PNG24:playstore/feature-graphic.png
echo "wrote playstore/feature-graphic.png"
