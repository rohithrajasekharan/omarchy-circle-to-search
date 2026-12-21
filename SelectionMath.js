.pragma library

var SEARCH_URLS = {
  google: "https://www.google.com/search?q=",
  brave: "https://search.brave.com/search?q=",
  duckduckgo: "https://duckduckgo.com/?q="
}

function computeBounds(points, maxWidth, maxHeight, padding, minSize) {
  if (!points || points.length < 2) return null

  var minX = points[0].x
  var maxX = points[0].x
  var minY = points[0].y
  var maxY = points[0].y

  for (var i = 1; i < points.length; i++) {
    var p = points[i]
    if (p.x < minX) minX = p.x
    if (p.x > maxX) maxX = p.x
    if (p.y < minY) minY = p.y
    if (p.y > maxY) maxY = p.y
  }

  var pad = Math.max(0, Number(padding) || 0)
  var x = Math.max(0, Math.floor(minX - pad))
  var y = Math.max(0, Math.floor(minY - pad))
  var right = Math.min(maxWidth, Math.ceil(maxX + pad))
  var bottom = Math.min(maxHeight, Math.ceil(maxY + pad))
  var w = right - x
  var h = bottom - y
  var threshold = Math.max(8, Number(minSize) || 16)

  if (w < threshold || h < threshold) return null

  return { x: x, y: y, width: w, height: h }
}

function clampToolbarPosition(bounds, barWidth, barHeight, screenWidth, screenHeight, margin) {
  var gap = Math.max(8, Number(margin) || 12)
  var idealX = bounds.x + (bounds.width - barWidth) / 2
  var x = Math.max(gap, Math.min(screenWidth - barWidth - gap, idealX))

  var belowY = bounds.y + bounds.height + gap
  var aboveY = bounds.y - barHeight - gap
  var y = belowY

  if (belowY + barHeight + gap > screenHeight) {
    if (aboveY >= gap) y = aboveY
    else y = Math.max(gap, screenHeight - barHeight - gap)
  }

  return { x: Math.round(x), y: Math.round(y) }
}

// Scale a size down so its longest side is at most maxDim (never up).
function fitWithin(width, height, maxDim) {
  var w = Math.max(1, Math.round(width))
  var h = Math.max(1, Math.round(height))
  var longest = Math.max(w, h)
  if (longest <= maxDim) return { width: w, height: h }
  var k = maxDim / longest
  return { width: Math.max(1, Math.round(w * k)), height: Math.max(1, Math.round(h * k)) }
}

// Smoothed freehand stroke as an SVG path: quadratic curves through midpoints.
function strokeSvg(points) {
  if (!points || points.length < 2) return ""
  var parts = ["M", points[0].x, points[0].y]
  for (var i = 1; i < points.length; i++) {
    var prev = points[i - 1]
    var cur = points[i]
    parts.push("Q", prev.x, prev.y, (prev.x + cur.x) / 2, (prev.y + cur.y) / 2)
  }
  var last = points[points.length - 1]
  parts.push("L", last.x, last.y)
  return parts.join(" ")
}

function cornerRadius(b) {
  return Math.min(18, Math.min(b.width, b.height) / 5)
}

function roundedRectSvg(b, r) {
  var x = b.x, y = b.y, w = b.width, h = b.height
  var a = " A " + r + " " + r + " 0 0 1 "
  return "M " + (x + r) + " " + y
    + " H " + (x + w - r) + a + (x + w) + " " + (y + r)
    + " V " + (y + h - r) + a + (x + w - r) + " " + (y + h)
    + " H " + (x + r) + a + x + " " + (y + h - r)
    + " V " + (y + r) + a + (x + r) + " " + y + " Z"
}

// Full-screen scrim with the selection punched out (use with OddEvenFill).
function scrimSvg(b, width, height) {
  var outer = "M 0 0 H " + width + " V " + height + " H 0 Z"
  if (!b) return outer
  return outer + " " + roundedRectSvg(b, cornerRadius(b))
}

function cornersSvg(b) {
  var r = cornerRadius(b)
  var arm = Math.min(26, Math.min(b.width, b.height) * 0.25)
  var x = b.x, y = b.y, w = b.width, h = b.height
  var a = " A " + r + " " + r + " 0 0 1 "
  return "M " + x + " " + (y + arm) + " V " + (y + r) + a + (x + r) + " " + y + " H " + (x + arm)
    + " M " + (x + w - arm) + " " + y + " H " + (x + w - r) + a + (x + w) + " " + (y + r) + " V " + (y + arm)
    + " M " + (x + w) + " " + (y + h - arm) + " V " + (y + h - r) + a + (x + w - r) + " " + (y + h) + " H " + (x + w - arm)
    + " M " + (x + arm) + " " + (y + h) + " H " + (x + r) + a + x + " " + (y + h - r) + " V " + (y + h - arm)
}

function normalizeConfig(raw) {
  var cfg = raw && typeof raw === "object" ? raw : {}
  var engine = String(cfg.engine || "google").toLowerCase()
  if (!SEARCH_URLS.hasOwnProperty(engine)) engine = "google"

  return {
    engine: engine,
    instantSearch: cfg.instantSearch === true,
    ocrLang: String(cfg.ocrLang || "eng").replace(/[^a-zA-Z0-9_+]/g, "").slice(0, 64) || "eng"
  }
}

function searchUrl(engine, query) {
  var base = SEARCH_URLS.hasOwnProperty(engine) ? SEARCH_URLS[engine] : SEARCH_URLS.google
  return base + encodeURIComponent(String(query || "").slice(0, 1000))
}

// Symbols tesseract makes out of icons and textures; dropped at line edges.
var ICON_NOISE = /^[®©™•·¢¤§¶°«»‹›¦¬¯´¸¨¥£€@|\\\/~^*_=+<>¡¿]$/
var CODE_PUNCT = /^[{}()\[\];,]+$/

// Text from tesseract's TSV output, without the noise it reads into
// backgrounds: lines whose words it is not confident about are dropped, and
// stray icon glyphs at line edges go too. Indentation is kept roughly, from
// the words' positions, so code survives a copy.
function ocrFromTsv(raw) {
  var rows = String(raw || "").split("\n")
  var lines = []
  var byKey = {}
  for (var i = 1; i < rows.length; i++) {
    var c = rows[i].split("\t")
    if (c.length < 12 || c[0] !== "5") continue
    var text = c[11].trim()
    var conf = Number(c[10])
    if (!text || !(conf >= 0)) continue
    var key = c[2] + "/" + c[3] + "/" + c[4]
    var line = byKey[key]
    if (!line) {
      line = byKey[key] = { block: c[2], words: [] }
      lines.push(line)
    }
    line.words.push({ text: text, conf: conf, left: Number(c[6]), width: Number(c[8]) })
  }

  var kept = []
  var charW = 0, chars = 0
  for (var j = 0; j < lines.length; j++) {
    var words = lines[j].words
    while (words.length > 1 && ICON_NOISE.test(words[0].text)) words.shift()
    while (words.length > 1 && ICON_NOISE.test(words[words.length - 1].text)) words.pop()
    if (words.length === 1 && ICON_NOISE.test(words[0].text)) continue

    var sum = 0, strong = false
    for (var k = 0; k < words.length; k++) {
      sum += words[k].conf
      if (words[k].conf >= 70 && words[k].text.replace(/[^A-Za-z0-9]/g, "").length >= 3) strong = true
    }
    var mean = sum / words.length
    var joined = words.map(function(w) { return w.text }).join(" ")
    // Noise comes as short lines of unsure fragments. Keep a line with a real
    // word, several words, a code bracket, or one tesseract is sure about.
    var keep = (strong && mean >= 50)
      || (words.length >= 3 && mean >= 60)
      || (CODE_PUNCT.test(joined) && mean >= 35)
      || mean >= 85
    if (!keep) continue

    for (k = 0; k < words.length; k++) {
      charW += words[k].width
      chars += words[k].text.length
    }
    kept.push({ block: lines[j].block, left: words[0].left, text: joined })
  }
  if (kept.length === 0) return ""

  var cw = chars > 0 ? charW / chars : 1
  var minLeft = kept[0].left
  for (j = 1; j < kept.length; j++) minLeft = Math.min(minLeft, kept[j].left)

  var out = []
  for (j = 0; j < kept.length; j++) {
    if (j > 0 && kept[j].block !== kept[j - 1].block) out.push("")
    var indent = Math.min(40, Math.round((kept[j].left - minLeft) / cw))
    out.push(new Array(indent + 1).join(" ") + kept[j].text)
  }
  return out.join("\n").replace(/\n{3,}/g, "\n\n").replace(/^\n+|\s+$/g, "").slice(0, 10000)
}

function oneLine(text, max) {
  return String(text || "").replace(/\s+/g, " ").trim().slice(0, max || 1000)
}

// Only plain http(s) URLs with a host and no whitespace, quotes or markup.
function isHttpUrl(value) {
  var s = String(value || "")
  return s.length <= 2048 && /^https?:\/\/[^\s\/?#<>"'`\\]+[^\s<>"'`\\]*$/i.test(s)
}

function stripMarkup(value) {
  return String(value || "").replace(/[<>&]/g, "")
}

// Safe for notification sinks: no markup, one line, bounded, quoted so it can
// never be mistaken for a command-line flag.
function preview(text, max) {
  return "“" + stripMarkup(oneLine(text, max || 80)) + "”"
}

function safeJsonParse(raw, fallback) {
  try {
    return JSON.parse(String(raw || ""))
  } catch (e) {
    return fallback
  }
}
