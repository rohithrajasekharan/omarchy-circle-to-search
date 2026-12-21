import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "SelectionMath.js" as MathHelper

// Circle to Search.
//
// Fast path: the screen is frozen in-process with the compositor's screencopy
// (no grim, no PNG round trip), the selection is cropped on the GPU at native
// resolution, and QR + OCR run in parallel the moment the mouse is released so
// every action afterwards is instant.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null

  readonly property string lensScript: Qt.resolvedUrl("scripts/lens.sh").toString().replace(/^file:\/\//, "")
  readonly property string configPath: Quickshell.env("HOME") + "/.config/omarchy/circle-to-search.json"
  // Screenshots live only in an owner-only folder inside XDG_RUNTIME_DIR (a
  // per-user tmpfs). Without one that verifies as private, nothing is captured.
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  readonly property string workDir: runtimeDir.length > 0 ? runtimeDir + "/circle-to-search" : ""
  property bool workDirReady: false
  readonly property string glyph: "\u{F0978}"

  property bool opened: false
  property bool drawing: false
  property bool hasSelection: false
  property bool cropping: false
  property bool busy: false

  property var strokePoints: []
  property var selectionBounds: null
  property string statusMessage: ""

  // Per-selection results. selectionSerial invalidates late async results.
  property int selectionSerial: 0
  property string cropPath: ""
  property string ocrPath: ""
  property var cropGrab: null
  property bool ocrDone: false
  property string ocrText: ""
  property string qrValue: ""
  readonly property bool qrIsUrl: MathHelper.isHttpUrl(qrValue)
  property string pendingAction: ""

  property var config: MathHelper.normalizeConfig({})

  readonly property bool frozen: stillLoader.item !== null && stillLoader.item.hasContent
  readonly property color accentColor: Commons.Color.accent
  readonly property color accentInk: (0.299 * accentColor.r + 0.587 * accentColor.g + 0.114 * accentColor.b) > 0.58 ? "#101315" : "#ffffff"
  readonly property color surfaceColor: Commons.Color.popups.background
  readonly property color surfaceText: Commons.Color.popups.text
  readonly property color scrimColor: Qt.rgba(0.03, 0.04, 0.06, 0.42)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  FileView {
    id: configFile
    path: root.configPath
    watchChanges: true
    printErrors: false
    onLoaded: root.config = MathHelper.normalizeConfig(MathHelper.safeJsonParse(text(), {}))
    onFileChanged: reload()
  }

  Component.onCompleted: prepareWorkDir(false)

  // Create (or verify) the private folder, then clear only this plugin's own
  // leftovers from a shell that died mid-capture: crops named
  // circle-to-search-<time>-<n>.* and Lens pages over a minute old. An existing
  // folder is never modified; if it is not owner-only, capture is refused.
  Process {
    id: workDirCheck
    property bool openAfter: false
    command: ["sh", "-c", [
      'r=$1; d=$r/circle-to-search',
      'case $r in /*) ;; *) exit 1 ;; esac',
      '[ -d "$r" ] && [ ! -L "$r" ] && [ -O "$r" ] || exit 1',
      '[ -e "$d" ] || [ -L "$d" ] || mkdir -m 700 -- "$d" || exit 1',
      '[ -d "$d" ] && [ ! -L "$d" ] && [ -O "$d" ] || exit 1',
      '[ "$(stat -c %a -- "$d")" = 700 ] || exit 1',
      'find "$d" -mindepth 1 -maxdepth 1 -type f -user "$(id -u)" -regextype posix-extended \\( '
        + '-regex ".*/circle-to-search-[0-9]+-[0-9]+(\\\\.ocr)?\\\\.(png|jpg)" -o \\( '
        + '-regex ".*/circle-to-search-lens-[A-Za-z0-9]{8}\\\\.html" -mmin +1 \\) \\) -delete'
    ].join("\n"), "sh", root.runtimeDir]
    onExited: function(code) {
      root.workDirReady = code === 0 && root.runtimeDir.length > 0
      var openNow = openAfter
      openAfter = false
      if (!openNow) return
      if (root.workDirReady) root.open()
      else root.notify(strings.t("noRuntimeDir", "Needs a private XDG_RUNTIME_DIR to capture the screen"), "", true)
    }
  }

  function prepareWorkDir(openAfter) {
    if (workDirCheck.running) {
      if (openAfter) workDirCheck.openAfter = true
      return
    }
    workDirCheck.openAfter = openAfter
    workDirCheck.running = true
  }

  // ---------------------------------------------------------------- lifecycle

  function toggle() {
    if (root.opened) dismiss()
    else open()
  }

  function open() {
    if (root.opened) return
    if (!root.workDirReady) return prepareWorkDir(true)
    resetSelection()
    root.opened = true
  }

  function dismiss() {
    root.opened = false
    resetSelection()
  }

  function newPath(ext) {
    return root.workDir + "/circle-to-search-" + Date.now() + "-" + root.selectionSerial + "." + ext
  }

  // Saved files get owner-only permissions too (the folder already is 700).
  function saveImage(result, path) {
    if (!result.saveToFile(path)) {
      root.workDirReady = false
      return false
    }
    Quickshell.execDetached(["chmod", "600", "--", path])
    return true
  }

  function discardFiles() {
    var paths = [root.cropPath, root.ocrPath].filter(function(p) { return p.length > 0 })
    if (paths.length > 0) Quickshell.execDetached(["rm", "-f", "--"].concat(paths))
    root.cropPath = ""
    root.ocrPath = ""
    root.cropGrab = null
  }

  function resetSelection() {
    root.selectionSerial++
    cancelProcs()
    discardFiles()
    root.drawing = false
    root.hasSelection = false
    root.cropping = false
    root.busy = false
    root.strokePoints = []
    root.selectionBounds = null
    root.statusMessage = ""
    root.ocrDone = false
    root.ocrText = ""
    root.qrValue = ""
    root.pendingAction = ""
  }

  function notify(title, body, critical) {
    var cmd = ["omarchy-notification-send", "-g", root.glyph]
    if (critical) cmd.push("-u", "critical")
    cmd.push(MathHelper.stripMarkup(title))
    if (body) cmd.push(body)
    Quickshell.execDetached(cmd)
  }

  function openUrl(url) {
    if (!/^(https?|file):\/\//.test(url)) return false
    Quickshell.execDetached(["sh", "-c",
      'command -v omarchy-launch-browser >/dev/null && exec omarchy-launch-browser "$1"; exec xdg-open "$1"',
      "sh", url])
    return true
  }

  // ---------------------------------------------------------------- selection

  // Physical pixels per logical pixel of the frozen frame (fractional scaling).
  function bufferScale() {
    var still = stillLoader.item
    if (still && still.sourceSize.width > 0 && overlay.width > 0) return still.sourceSize.width / overlay.width
    return overlay.devicePixelRatio > 0 ? overlay.devicePixelRatio : 1
  }

  function finishSelection(bounds) {
    root.selectionSerial++
    discardFiles()
    root.selectionBounds = bounds
    root.hasSelection = true
    root.cropping = true
    root.ocrDone = false
    root.ocrText = ""
    root.qrValue = ""
    root.pendingAction = root.config.instantSearch ? "lens" : ""

    var serial = root.selectionSerial
    var k = bufferScale()
    // Let the crop layer pick up its new rect before grabbing it.
    Qt.callLater(function() {
      if (serial !== root.selectionSerial) return
      var ok = cropLayer.grabToImage(function(result) {
        if (serial !== root.selectionSerial || !root.opened) return
        var path = root.newPath("png")
        if (!root.saveImage(result, path)) {
          root.cropping = false
          root.pendingAction = ""
          root.statusMessage = strings.t("failed", "Something went wrong")
          return
        }
        root.cropGrab = result
        root.cropPath = path
        root.cropping = false
        root.scanQr()
        root.runPending()
      }, Qt.size(Math.round(bounds.width * k), Math.round(bounds.height * k)))
      if (!ok) {
        root.cropping = false
        root.statusMessage = strings.t("failed", "Something went wrong")
        return
      }

      // Tesseract reads screen-sized text far better at twice the size, so it
      // gets its own GPU-upscaled copy (capped to keep large crops quick).
      var ocrK = Math.max(k, 2)
      var ocrSize = MathHelper.fitWithin(bounds.width * ocrK, bounds.height * ocrK, 3200)
      var ocrOk = cropLayer.grabToImage(function(result) {
        if (serial !== root.selectionSerial || !root.opened) return
        var path = root.newPath("ocr.png")
        if (!root.saveImage(result, path)) return root.finishOcr("")
        root.ocrPath = path
        root.runOcr(path)
      }, Qt.size(ocrSize.width, ocrSize.height))
      if (!ocrOk) root.finishOcr("")
    })
  }

  // QR and OCR run in parallel; results arrive while the user picks an action.
  function scanQr() {
    run(["zbarimg", "--raw", "-q", root.cropPath], function(code, out) {
      root.qrValue = String(out || "").trim().slice(0, 2048)
    })
  }

  // TSV output carries per-word confidence, which is what separates real text
  // from the shapes tesseract reads into wallpapers, icons and textures.
  function runOcr(path) {
    var started = run(["tesseract", path, "stdout", "--oem", "1", "--psm", "3",
      "-l", root.config.ocrLang, "--dpi", "300", "tsv"], function(code, out) {
      root.finishOcr(code === 0 ? MathHelper.ocrFromTsv(out) : "")
    })
    if (!started) finishOcr("")
  }

  function finishOcr(text) {
    root.ocrText = text
    root.ocrDone = true
    if (root.pendingAction === "copy-text" || root.pendingAction === "search-text") root.runPending()
  }

  function runPending() {
    var action = root.pendingAction
    root.pendingAction = ""
    if (action === "lens") runLens()
    else if (action === "copy-image") runCopyImage()
    else if (action === "copy-text") runCopyText()
    else if (action === "search-text") runSearchText()
  }

  // Queue an action until its inputs exist. Returns true if it must wait.
  function deferUntilReady(action, needsOcr) {
    if (root.cropping || (needsOcr && !root.ocrDone)) {
      root.pendingAction = action
      root.statusMessage = needsOcr && !root.cropping ? strings.t("reading", "Reading text…") : ""
      return true
    }
    return false
  }

  // ---------------------------------------------------------------- actions

  function runLens() {
    if (!root.hasSelection || root.busy) return
    if (deferUntilReady("lens", false)) return
    root.busy = true
    root.statusMessage = strings.t("searching", "Opening in browser…")
    var serial = root.selectionSerial
    var full = root.cropGrab
    var size = MathHelper.fitWithin(selectionBounds.width * bufferScale(), selectionBounds.height * bufferScale(), 1600)
    var launch = function(result) {
      if (serial !== root.selectionSerial) return
      var jpg = root.newPath("jpg")
      if (!root.saveImage(result, jpg)) {
        root.busy = false
        root.statusMessage = strings.t("failed", "Something went wrong")
        return
      }
      root.runAction(["sh", root.lensScript, jpg], "", "")
    }
    var native = MathHelper.fitWithin(selectionBounds.width * bufferScale(), selectionBounds.height * bufferScale(), 1e9)
    if (size.width === native.width && size.height === native.height) launch(full)
    else if (!cropLayer.grabToImage(launch, Qt.size(size.width, size.height))) launch(full)
  }

  function runCopyImage() {
    if (!root.hasSelection || root.busy) return
    if (deferUntilReady("copy-image", false)) return
    runAction(["sh", "-c", 'exec wl-copy -t image/png < "$1"', "sh", root.cropPath],
      strings.t("copied", "Image copied to clipboard"), "")
  }

  function runCopyText() {
    if (!root.hasSelection || root.busy) return
    if (deferUntilReady("copy-text", true)) return
    if (!root.ocrText) {
      root.statusMessage = strings.t("noText", "No text detected in selection")
      return
    }
    runAction(["wl-copy", "-t", "text/plain;charset=utf-8", "--", root.ocrText],
      strings.t("textCopied", "Text copied to clipboard"), MathHelper.preview(root.ocrText, 80))
  }

  function runSearchText() {
    if (!root.hasSelection || root.busy) return
    if (deferUntilReady("search-text", true)) return
    var query = MathHelper.oneLine(root.ocrText, 1000)
    if (!query) {
      root.statusMessage = strings.t("noText", "No text detected in selection")
      return
    }
    if (root.openUrl(MathHelper.searchUrl(root.config.engine, query))) root.dismiss()
  }

  function runQr() {
    if (!root.hasSelection || root.busy || !root.qrValue) return
    if (root.qrIsUrl) {
      if (root.openUrl(root.qrValue)) root.dismiss()
      return
    }
    runAction(["wl-copy", "-t", "text/plain;charset=utf-8", "--", root.qrValue],
      strings.t("textCopied", "Text copied to clipboard"), MathHelper.preview(root.qrValue, 80))
  }

  // ---------------------------------------------------------------- processes

  // One short-lived Process per command, so a cancelled run can never block the
  // next one from starting. Callbacks drop results from an older selection.
  property var liveProcs: []

  Component {
    id: procComponent
    Process {
      id: proc
      property int serial: 0
      property var done: null
      property string out: ""
      stdout: StdioCollector { onStreamFinished: proc.out = this.text }
      onExited: function(code) {
        root.liveProcs = root.liveProcs.filter(function(p) { return p !== proc })
        var cb = proc.done
        proc.done = null
        if (cb && proc.serial === root.selectionSerial) cb(code, proc.out)
        proc.destroy()
      }
    }
  }

  function run(command, done) {
    var p = procComponent.createObject(root, { command: command, serial: root.selectionSerial, done: done })
    if (!p) return false
    root.liveProcs = root.liveProcs.concat([p])
    p.running = true
    return true
  }

  function cancelProcs() {
    for (var i = 0; i < root.liveProcs.length; i++) {
      root.liveProcs[i].done = null
      root.liveProcs[i].running = false
    }
  }

  function runAction(command, title, body) {
    root.busy = true
    run(command, function(code) {
      root.busy = false
      if (code === 0) {
        if (title) root.notify(title, body, false)
        root.dismiss()
      } else {
        root.statusMessage = strings.t("failed", "Something went wrong")
      }
    })
  }

  // ---------------------------------------------------------------- entry points

  GlobalShortcut {
    appid: "rohith"
    name: "circle-to-search"
    description: "Circle to Search: circle anything on screen to search"
    onPressed: root.toggle()
  }

  ShellIpc {
    target: "circle-to-search"

    function open(): string {
      root.open()
      return "ok"
    }

    function close(): string {
      root.dismiss()
      return "ok"
    }

    function toggle(): string {
      root.toggle()
      return "ok"
    }

    function status(): string {
      return JSON.stringify({
        opened: root.opened,
        frozen: root.frozen,
        engine: root.config.engine,
        instantSearch: root.config.instantSearch
      })
    }
  }

  // ---------------------------------------------------------------- overlay

  component PillButton: Rectangle {
    id: btn
    property string icon: ""
    property string label: ""
    property bool primary: false
    signal activated()

    readonly property color accent: Commons.Color.accent
    readonly property color surfaceText: Commons.Color.popups.text
    readonly property color accentInk: (0.299 * accent.r + 0.587 * accent.g + 0.114 * accent.b) > 0.58 ? "#101315" : "#ffffff"
    readonly property color ink: primary ? accentInk : surfaceText
    radius: Style.space(11)
    color: primary
      ? (mouse.containsMouse ? Qt.lighter(accent, 1.08) : accent)
      : (mouse.containsMouse ? Qt.rgba(surfaceText.r, surfaceText.g, surfaceText.b, 0.14) : "transparent")
    implicitWidth: label.length > 0 ? row.implicitWidth + Style.space(primary ? 18 : 14) : Style.space(32)
    implicitHeight: Style.space(32)

    Row {
      id: row
      anchors.centerIn: parent
      spacing: Style.space(5)
      Text {
        textFormat: Text.PlainText
        text: btn.icon
        color: btn.label.length > 0 ? btn.ink : Qt.rgba(btn.ink.r, btn.ink.g, btn.ink.b, 0.78)
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Text {
        visible: btn.label.length > 0
        textFormat: Text.PlainText
        text: btn.label
        color: btn.ink
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: btn.primary
      }
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.activated()
    }
  }

  OverlayWindow {
    id: overlay
    shown: root.opened
    WlrLayershell.namespace: "rohith-circle-to-search"

    onVisibleChanged: if (visible) keyFocus.forceActiveFocus()

    FocusScope {
      id: keyFocus
      anchors.fill: parent
      focus: root.opened

      Keys.onPressed: function(event) {
        var k = event.key
        if (k === Qt.Key_Escape) root.dismiss()
        else if (!root.hasSelection) return
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.runLens()
        else if (k === Qt.Key_C && (event.modifiers & Qt.ShiftModifier)) root.runCopyText()
        else if (k === Qt.Key_C) root.runCopyImage()
        else if (k === Qt.Key_Y) root.runCopyText()
        else if (k === Qt.Key_S) root.runSearchText()
        else if (k === Qt.Key_O && root.qrValue) root.runQr()
        else if (k === Qt.Key_R) root.resetSelection()
        else return
        event.accepted = true
      }

      // The frozen frame. A fresh capture per open; until it lands the window
      // stays fully transparent, so the compositor never captures our own UI.
      Loader {
        id: stillLoader
        anchors.fill: parent
        active: root.opened && overlay.targetScreen !== null
        sourceComponent: ScreencopyView {
          captureSource: overlay.targetScreen
          live: false
          paintCursor: false
        }
      }

      Item {
        id: ui
        anchors.fill: parent
        visible: root.frozen

        // Native-resolution copy of the selection; grabbed for the crop. It sits
        // exactly over the same pixels of the still, so it is visually inert.
        ShaderEffectSource {
          id: cropLayer
          readonly property var b: root.selectionBounds
          visible: b !== null
          x: b ? b.x : 0
          y: b ? b.y : 0
          width: b ? b.width : 1
          height: b ? b.height : 1
          sourceItem: stillLoader.item
          sourceRect: b ? Qt.rect(b.x, b.y, b.width, b.height) : Qt.rect(0, 0, 1, 1)
          textureSize: b ? Qt.size(Math.round(b.width * root.bufferScale()), Math.round(b.height * root.bufferScale())) : Qt.size(1, 1)
          mipmap: true
          smooth: true
        }

        // Scrim, selection outline and live stroke, all GPU paths: drawing
        // never repaints or uploads a full-screen bitmap.
        Shape {
          id: shapes
          anchors.fill: parent
          preferredRendererType: Shape.CurveRenderer

          readonly property var b: root.selectionBounds
          readonly property string outline: b ? MathHelper.roundedRectSvg(b, MathHelper.cornerRadius(b)) : ""

          ShapePath {
            strokeWidth: -1
            fillColor: root.scrimColor
            fillRule: ShapePath.OddEvenFill
            PathSvg { path: MathHelper.scrimSvg(shapes.b, overlay.width, overlay.height) }
          }

          // Selection: glow, accent edge, white corner brackets.
          ShapePath {
            fillColor: "transparent"
            strokeWidth: shapes.b ? 6 : -1
            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.35)
            PathSvg { path: shapes.outline }
          }
          ShapePath {
            fillColor: "transparent"
            strokeWidth: shapes.b ? 2 : -1
            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.95)
            PathSvg { path: shapes.outline }
          }
          ShapePath {
            fillColor: "transparent"
            strokeWidth: shapes.b ? 3.5 : -1
            strokeColor: "#ffffff"
            capStyle: ShapePath.RoundCap
            PathSvg { path: shapes.b ? MathHelper.cornersSvg(shapes.b) : "" }
          }
        }

        Shape {
          id: stroke
          anchors.fill: parent
          visible: root.drawing
          preferredRendererType: Shape.CurveRenderer
          readonly property string svg: root.drawing ? MathHelper.strokeSvg(root.strokePoints) : ""

          ShapePath {
            strokeWidth: 10
            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.42)
            fillColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.14)
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathSvg { path: stroke.svg }
          }
          ShapePath {
            strokeWidth: 4
            strokeColor: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.95)
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathSvg { path: stroke.svg }
          }
          ShapePath {
            strokeWidth: 1.6
            strokeColor: Qt.rgba(1, 1, 1, 0.85)
            fillColor: "transparent"
            joinStyle: ShapePath.RoundJoin
            capStyle: ShapePath.RoundCap
            PathSvg { path: stroke.svg }
          }
        }

        MouseArea {
          id: drawArea
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: root.busy ? Qt.BusyCursor : Qt.CrossCursor

          onPressed: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              if (root.hasSelection || root.drawing) root.resetSelection()
              else root.dismiss()
              return
            }
            if (root.busy) return
            root.resetSelection()
            root.drawing = true
            root.strokePoints = [{ x: mouse.x, y: mouse.y }]
          }

          onPositionChanged: function(mouse) {
            if (!root.drawing) return
            var pts = root.strokePoints
            var last = pts[pts.length - 1]
            var dx = mouse.x - last.x
            var dy = mouse.y - last.y
            if (dx * dx + dy * dy < 9) return
            pts.push({ x: mouse.x, y: mouse.y })
            root.strokePointsChanged()
          }

          onReleased: function(mouse) {
            if (mouse.button !== Qt.LeftButton || !root.drawing) return
            var pts = root.strokePoints
            pts.push({ x: mouse.x, y: mouse.y })
            root.drawing = false
            root.strokePoints = []
            var bounds = MathHelper.computeBounds(pts, overlay.width, overlay.height, 8, 18)
            if (bounds) root.finishSelection(bounds)
          }
        }

        // Top-center prompt.
        Rectangle {
          anchors.top: parent.top
          anchors.topMargin: Style.space(44)
          anchors.horizontalCenter: parent.horizontalCenter
          radius: height / 2
          color: Qt.rgba(root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b, 0.90)
          border.width: 1
          border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.5)
          implicitWidth: topRow.implicitWidth + Style.space(28)
          implicitHeight: topRow.implicitHeight + Style.space(14)
          visible: !root.hasSelection && !root.drawing

          Row {
            id: topRow
            anchors.centerIn: parent
            spacing: Style.space(10)

            Text {
              textFormat: Text.PlainText
              text: root.glyph
              color: root.accentColor
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              anchors.verticalCenter: parent.verticalCenter
            }

            Column {
              spacing: Style.space(1)
              Text {
                textFormat: Text.PlainText
                text: strings.t("draw", "Circle anything to search")
                color: root.surfaceText
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
              }
              Text {
                textFormat: Text.PlainText
                text: strings.t("keys", "Esc to cancel · Right-click to redraw")
                color: Qt.rgba(root.surfaceText.r, root.surfaceText.g, root.surfaceText.b, 0.68)
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
              }
            }
          }
        }

        // Floating toolbar next to the selection.
        Rectangle {
          id: actionPill
          readonly property var pos: root.selectionBounds
            ? MathHelper.clampToolbarPosition(root.selectionBounds, implicitWidth, implicitHeight, overlay.width, overlay.height, 14)
            : ({ x: 0, y: 0 })

          x: pos.x
          y: pos.y
          radius: Style.space(16)
          color: Qt.rgba(root.surfaceColor.r, root.surfaceColor.g, root.surfaceColor.b, 0.94)
          border.width: 1
          border.color: Qt.rgba(root.accentColor.r, root.accentColor.g, root.accentColor.b, 0.55)
          implicitWidth: pillContent.implicitWidth + Style.space(16)
          implicitHeight: pillContent.implicitHeight + Style.space(12)
          visible: root.hasSelection && opacity > 0
          opacity: root.hasSelection ? 1 : 0
          scale: root.hasSelection ? 1 : 0.96

          Behavior on opacity { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
          Behavior on scale { NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }

          Column {
            id: pillContent
            anchors.centerIn: parent
            spacing: Style.space(6)

            Row {
              spacing: Style.space(4)

              PillButton {
                primary: true
                icon: root.glyph
                label: strings.t("lens", "Lens")
                onActivated: root.runLens()
              }
              PillButton {
                visible: root.qrValue.length > 0
                icon: "\u{F0432}"
                label: root.qrIsUrl ? strings.t("openLink", "Open link") : strings.t("copyQr", "Copy QR")
                onActivated: root.runQr()
              }
              PillButton {
                visible: !root.ocrDone || root.ocrText.length > 0
                icon: "\u{F0349}"
                label: strings.t("searchText", "Search text")
                onActivated: root.runSearchText()
              }
              PillButton {
                visible: !root.ocrDone || root.ocrText.length > 0
                icon: "\u{F113D}"
                label: strings.t("copyText", "Copy text")
                onActivated: root.runCopyText()
              }
              PillButton {
                icon: "\u{F018F}"
                label: strings.t("copyImage", "Copy image")
                onActivated: root.runCopyImage()
              }
              PillButton {
                icon: "\u{F0156}"
                onActivated: root.dismiss()
              }
            }

            Text {
              visible: root.statusMessage.length > 0
              textFormat: Text.PlainText
              text: root.statusMessage
              color: Qt.rgba(root.surfaceText.r, root.surfaceText.g, root.surfaceText.b, 0.78)
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              anchors.horizontalCenter: parent.horizontalCenter
            }
          }
        }
      }
    }
  }
}
