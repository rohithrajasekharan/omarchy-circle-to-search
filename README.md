# Circle to Search for Omarchy

![Circle to Search: a selection around a card on screen, with the Lens, Open link, Search text, Copy text and Copy image toolbar](preview.png)

Circle anything on screen to search it with Google Lens, search or copy its
text, open a QR code, or copy the image.

The screen is frozen in the shell itself through the compositor's screencopy,
and the selection is cropped on the GPU at native resolution. QR detection and
OCR start the moment you let go of the mouse and run in parallel, so the
toolbar's actions are instant. There is no Python and no screenshot round trip
through `grim`.

> An independent, community-made plugin for Omarchy. It is not affiliated with,
> endorsed by or sponsored by Google, and it is not Google's Circle to Search
> feature for Android. See the [disclaimer](#disclaimer).

## Install

It needs these Arch packages: `tesseract`, `tesseract-data-eng`, `zbar` and
`wl-clipboard`. For OCR in other languages, add `tesseract-data-<lang>` and set
`ocrLang` (below). Then:

```bash
omarchy plugin add https://github.com/rohithrajasekharan/omarchy-circle-to-search.git --enable
```

Update later with `omarchy plugin update rohith.circle-to-search`.

## Remove

```bash
omarchy plugin remove rohith.circle-to-search
rm -f ~/.config/omarchy/circle-to-search.json
```

Also delete the shortcut binding below from `~/.config/hypr/bindings.lua` if
you added it.

## Shortcut

The plugin registers the global shortcut `rohith:circle-to-search`. Bind it in
`~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + SHIFT + L", "Circle to Search", function()
  hl.dispatch(hl.dsp.global("rohith:circle-to-search"))
end)
```

You can also click the bar widget, or run `omarchy-shell circle-to-search toggle`.

## Use

Draw around something, then:

| Key | Action |
| --- | --- |
| Enter | Search with Google Lens |
| S | Search the detected text |
| Shift+C / Y | Copy the detected text |
| C | Copy the image |
| O | Open the QR link (or copy the QR text) |
| R / right-click | Redraw |
| Esc | Close |

## Settings

`~/.config/omarchy/circle-to-search.json`:

```json
{
  "engine": "google",
  "instantSearch": false,
  "ocrLang": "eng"
}
```

- `engine`: `google`, `brave` or `duckduckgo`, for text search.
- `instantSearch`: open Google Lens as soon as you release the mouse. This can
  also be toggled from the bar widget's right-click card.
- `ocrLang`: a Tesseract language, such as `eng`, `deu` or `eng+fra`.

## Privacy

QR codes and text are read on your machine. Only Google Lens sends anything
off it: the cropped image, uploaded by your own browser from a temporary page
that is deleted after 30 seconds. Text search sends the detected text to the
search engine you picked.

Screenshots never touch disk. Crops are kept in an owner-only folder
(`$XDG_RUNTIME_DIR/circle-to-search`, mode 700, in memory). The plugin checks
that folder is private when the shell starts and again if a save ever fails;
without a private `XDG_RUNTIME_DIR` it refuses to capture. Crops are deleted when the overlay closes, and the plugin's
own leftovers (files it named) are cleared when the shell starts; nothing else
in that folder is touched, and an existing folder that is not owner-only is
refused rather than changed. The clipboard is only changed by the Copy
actions you choose: Lens never puts the image on the clipboard.

## Development

Clone into `~/.config/omarchy/plugins/rohith.circle-to-search`, then:

```bash
omarchy plugin validate .
node tests/selection-math.test.js
```

The shell does not always swap a running service on hot reload; run
`omarchy-restart-shell` to load edits to `Service.qml`.

Issues and pull requests are welcome. Keep plugin text in `i18n/` and render
dynamic text as plain text.

## Disclaimer

This is an independent open-source project made for the Omarchy desktop. It is
not affiliated with, endorsed by, sponsored by or otherwise connected to Google
LLC or its Android "Circle to Search" feature. It contains no Google code,
designs, icons or other assets, and is not built on Google software. Its own
code is original and released under the MIT license.

Google and Google Lens are trademarks of Google LLC, and "Circle to Search" is
a name Google uses for one of its products. These names appear here only to
describe what the plugin does and which service it can hand an image to. All
other trademarks belong to their respective owners.

Google Lens is a third-party service. When you choose Lens, your browser sends
the selected image to Google, and Google's own terms and privacy policy apply.
This project does not control and is not responsible for that service, which
can change or stop working at any time.

The software is provided "as is", without warranty of any kind, as set out in
the [license](LICENSE).

## License

[MIT](LICENSE)
