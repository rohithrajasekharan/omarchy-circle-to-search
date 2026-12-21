# Changelog

## 1.1.0

- Freeze the screen in the shell with the compositor's screencopy instead of
  `grim`, and crop the selection on the GPU at native resolution. The overlay
  opens in a frame or two.
- Read QR codes and text in parallel as soon as the selection is made.
- OCR reads a 2x copy of the selection and drops low-confidence lines, so text
  over wallpapers, icons and textures comes out clean.
- New actions: search the detected text, and open (or copy) a QR code.
- Google Lens uploads a smaller JPEG; the helper is a short POSIX shell script.
- No more Python or Pillow dependency.
- The service reloads with the shell's plugin reload (no `keepLoaded`).
- Crops live only in a verified owner-only folder in `$XDG_RUNTIME_DIR`; with
  no private runtime directory the plugin refuses to capture instead of
  falling back to disk. Startup cleanup removes only files the plugin named,
  and an existing folder is verified, never modified.
- Google Lens no longer copies the image to the clipboard; only Copy image
  does.

## 1.0.0

- First release.
