#!/bin/sh
# Open a Google Lens visual search for an image in the default browser.
#
# Usage: lens.sh <image.jpg> [clipboard.png]
#
# Writes a self-submitting upload page next to the image (in the private
# runtime dir), opens it, and removes it after 30 seconds. The image leaves
# this machine only through the browser's own upload to Google Lens. The
# optional PNG is also put on the clipboard as a fallback. The image argument
# is consumed (deleted) once the page is written.

set -eu

img=${1:?image required}
clip=${2:-}
[ -f "$img" ] || exit 1

umask 077
dir=$(cd -- "$(dirname -- "$img")" && pwd -P)
html=$(mktemp -p "$dir" circle-to-search-lens-XXXXXXXX.html)
trap 'rm -f -- "$img"' EXIT

case $img in
  *.png) mime=image/png ;;
  *) mime=image/jpeg ;;
esac

if [ -n "$clip" ] && [ -f "$clip" ]; then
  wl-copy -t image/png <"$clip" >/dev/null 2>&1 || true
fi

head='<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>Searching with Google Lens…</title>
<style>
:root { color-scheme: dark light; }
body { margin: 0; min-height: 100vh; display: grid; place-items: center; font-family: system-ui, sans-serif; background: #101315; color: #e6e8ea; }
.card { text-align: center; max-width: 420px; padding: 28px 32px; border-radius: 16px; background: rgba(255,255,255,.06); border: 1px solid rgba(255,255,255,.12); }
p { margin: 0 0 16px; opacity: .85; font-size: 14px; }
button { appearance: none; border: 0; border-radius: 10px; padding: 10px 18px; font-size: 14px; font-weight: 600; cursor: pointer; background: #8ab4f8; color: #101315; }
</style>
</head>
<body>
<div class="card">
<p>Opening visual search in Google Lens…</p>
<form id="f" method="POST" action="https://lens.google.com/v3/upload" enctype="multipart/form-data">
<input id="i" type="file" name="encoded_image" hidden>
<input type="hidden" name="sbisrc" value="Chromium">
<button type="submit">Search with Google Lens</button>
</form>
</div>
<script>
(function () {'

tail='  try {
    var raw = atob(b64), bytes = new Uint8Array(raw.length);
    for (var k = 0; k < raw.length; k++) bytes[k] = raw.charCodeAt(k);
    var dt = new DataTransfer();
    dt.items.add(new File([bytes], mime === "image/png" ? "image.png" : "image.jpg", { type: mime }));
    document.getElementById("i").files = dt.files;
    document.getElementById("f").submit();
  } catch (e) { console.error("Circle to Search upload failed:", e); }
})();
</script>
</body>
</html>'

{
  printf '%s\n' "$head"
  printf '  var mime = "%s";\n  var b64 = "' "$mime"
  base64 -w0 -- "$img"
  printf '";\n%s\n' "$tail"
} >"$html"

url="file://$html"
if command -v omarchy-launch-browser >/dev/null 2>&1; then
  setsid -f omarchy-launch-browser "$url" </dev/null >/dev/null 2>&1
else
  setsid -f xdg-open "$url" </dev/null >/dev/null 2>&1
fi

# The browser reads the page within a moment; don't leave it around.
setsid -f sh -c 'sleep 30; rm -f -- "$1"' sh "$html" </dev/null >/dev/null 2>&1
