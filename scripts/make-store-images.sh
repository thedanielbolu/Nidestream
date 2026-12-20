#!/usr/bin/env bash
# Renders the store images with headless Chrome. The popup and the button in them are the extension's own files, shown
# with sample data (scripts/store-images/sample.js):
#   build/store/screenshot-1280x800.png   Chrome Web Store screenshot (also fine for Firefox Add-ons)
#   build/store/promo-440x280.png         Chrome Web Store small promo tile
#   build/store/store-icon-128x128.png    Chrome Web Store store icon
#   docs/assets/screenshot.png            The picture on the website
set -euo pipefail
cd "$(dirname "$0")/.."

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[[ -x "$CHROME" ]] || { echo "Needs Google Chrome in /Applications"; exit 1; }
if [[ ! -f build/icons/AppIcon.iconset/icon_512x512@2x.png ]]; then
  swift scripts/make-icons.swift build/icons >/dev/null
fi

OUT=build/store
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
cp scripts/store-images/{screenshot,promo}.html "$WORK/"
# The real popup and content script, in which sample.js answers for the browser.
rsync -a BrowserExtension/ "$WORK/extension/"
cp scripts/store-images/{page.html,sample.js} "$WORK/extension/"
sed -i '' 's|<script src="popup.js">|<script src="sample.js"></script>&|' "$WORK/extension/popup.html"
grep -q 'src="sample.js"' "$WORK/extension/popup.html"
# Nothing fades in, or a slow Mac would take the picture halfway.
sed -i '' -E 's/(--duration-[a-z]+): [0-9]+ms/\1: 0ms/' "$WORK/extension/popup.css" "$WORK/extension/content.js"
if grep -hE -- '--duration-[a-z]+: ' "$WORK/extension/popup.css" "$WORK/extension/content.js" | grep -v ': 0ms'; then
  echo "These durations weren't set to 0"; exit 1
fi
cp build/icons/AppIcon.iconset/icon_512x512@2x.png "$WORK/icon.png"

render() { # page width height output [scale] [another option]
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --no-first-run --user-data-dir="$WORK/profile" \
    --force-device-scale-factor="${5:-1}" --window-size="$2,$3" --virtual-time-budget=4000 ${6:+"$6"} --screenshot="$4" "file://$WORK/$1" >/dev/null 2>&1
  echo "› $4"
}
render screenshot.html 1280 800 "$PWD/$OUT/screenshot-1280x800.png"
render promo.html 440 280 "$PWD/$OUT/promo-440x280.png"
render "screenshot.html#site" 820 640 "$PWD/docs/assets/screenshot.png" 2
# The store wants the artwork 96 wide with clear space around it. In icon.png it is 824 of 1024.
echo '<!doctype html><img src="icon.png" style="position:absolute;left:4.35px;top:4.35px;width:119.3px">' > "$WORK/icon.html"
render icon.html 128 128 "$PWD/$OUT/store-icon-128x128.png" 1 --default-background-color=00000000
