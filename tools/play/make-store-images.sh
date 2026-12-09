#!/bin/bash
# Makes the Google Play store images (#127) from the website's screenshots and the logo.
#
# Play accepts phone screenshots whose long side is at most twice the short side, so the
# 9:19.5 phone screenshots are widened to exactly 1:2 by repeating their edge columns (the
# app's background), then scaled to 1080 px wide. The 1024x500 feature graphic is drawn from
# branding/koalino.svg in the brand colour (branding/tokens.json).
#
# Usage: tools/play/make-store-images.sh
# Output: fastlane/metadata/android/en-US/images/{featureGraphic.png,phoneScreenshots/*.png}
# Needs: ImageMagick 7 (magick) and rsvg-convert.
set -euo pipefail
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
IMAGES=$REPO/fastlane/metadata/android/en-US/images
mkdir -p "$IMAGES/phoneScreenshots"

# Widens a screenshot to a 1:2 ratio with its own edge pixels, then scales it to 1080x2160.
# $1: source PNG; $2: output PNG.
make_screenshot() {
  local height width
  height=$(magick identify -format '%h' "$1")
  width=$((height / 2))
  magick "$1" -alpha off -virtual-pixel edge \
    -set option:distort:viewport "${width}x${height}-$(( (width - $(magick identify -format '%w' "$1")) / 2 ))+0" \
    -distort SRT 0 +repage -filter Lanczos -resize 1080x2160! "$2"
}

make_screenshot "$REPO/site/screens/guide/phone-record.png" "$IMAGES/phoneScreenshots/1_record.png"
make_screenshot "$REPO/site/screens/phone.png" "$IMAGES/phoneScreenshots/2_meeting.png"
make_screenshot "$REPO/site/screens/guide/phone-pair-code.png" "$IMAGES/phoneScreenshots/3_pair.png"
make_screenshot "$REPO/site/screens/guide/phone-paired.png" "$IMAGES/phoneScreenshots/4_paired.png"

# Feature graphic: the logo on the left, the name and the tagline on the right.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rsvg-convert -w 380 -h 380 "$REPO/branding/koalino.svg" -o "$work/logo.png"
magick -size 1024x500 xc:'#571775' \
  "$work/logo.png" -geometry +60+60 -composite \
  -fill white -font DejaVu-Sans-Bold -pointsize 84 -annotate +480+215 'Koalino' \
  -font DejaVu-Sans -pointsize 34 -annotate +484+285 'Private meeting notes' \
  -fill '#d9b8ec' -pointsize 28 -annotate +484+340 'Recorded, transcribed and' \
  -annotate +484+378 'summarized on your devices' \
  "$IMAGES/featureGraphic.png"
