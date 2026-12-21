# Circle to Search for Omarchy

![Circle to Search: a selection around a card on screen, with the Lens, Open link, Search text, Copy text and Copy image toolbar](preview.png)

Circle anything on screen to search it with Google Lens, search or copy its
text, open a QR code, or copy the image.

The screen is frozen in the shell itself through the compositor's screencopy,
and the selection is cropped on the GPU at native resolution. QR detection and
OCR start the moment you let go of the mouse and run in parallel, so the
toolbar's actions are instant. There is no Python and no screenshot round trip
through `grim`.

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
search engine you picked. Crops live in `$XDG_RUNTIME_DIR` (private and in
memory) and are deleted when the overlay closes.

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

## License

[MIT](LICENSE)
