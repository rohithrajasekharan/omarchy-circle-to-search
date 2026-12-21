// Run with: node tests/selection-math.test.js
"use strict"
const assert = require("assert")
const fs = require("fs")
const path = require("path")
const vm = require("vm")

// SelectionMath.js is a QML JavaScript library; drop its pragma and load it.
const source = fs.readFileSync(path.join(__dirname, "..", "SelectionMath.js"), "utf8")
  .replace(/^\.pragma library\s*/, "")
const M = {}
vm.runInNewContext(source, M)

let passed = 0
function test(name, fn) {
  fn()
  passed++
  console.log("ok - " + name)
}

function tsv(lines) {
  // lines: [[block, par, line, conf, text, left?, width?], ...]
  const header = "level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext"
  const rows = lines.map(([b, p, l, conf, text, left = 0, width = 10 * text.length]) =>
    ["5", "1", b, p, l, "1", left, "0", width, "20", conf, text].join("\t"))
  return [header].concat(rows).join("\n")
}

test("computeBounds pads, clamps and rejects tiny selections", () => {
  const b = M.computeBounds([{ x: 10, y: 10 }, { x: 60, y: 60 }], 50, 100, 8, 18)
  assert.deepStrictEqual(JSON.parse(JSON.stringify(b)), { x: 2, y: 2, width: 48, height: 66 })
  assert.strictEqual(M.computeBounds([{ x: 1, y: 1 }, { x: 3, y: 3 }], 100, 100, 0, 18), null)
  assert.strictEqual(M.computeBounds([{ x: 1, y: 1 }], 100, 100, 0, 18), null)
})

test("clampToolbarPosition keeps the toolbar on screen", () => {
  const below = M.clampToolbarPosition({ x: 100, y: 100, width: 200, height: 100 }, 120, 40, 1920, 1080, 14)
  assert.deepStrictEqual(JSON.parse(JSON.stringify(below)), { x: 140, y: 214 })
  const above = M.clampToolbarPosition({ x: 0, y: 900, width: 200, height: 170 }, 120, 40, 1920, 1080, 14)
  assert.strictEqual(above.y, 900 - 40 - 14)
  assert.strictEqual(above.x, 40)
})

test("fitWithin only scales down", () => {
  assert.deepStrictEqual(JSON.parse(JSON.stringify(M.fitWithin(3200, 1000, 1600))), { width: 1600, height: 500 })
  assert.deepStrictEqual(JSON.parse(JSON.stringify(M.fitWithin(300, 200, 1600))), { width: 300, height: 200 })
})

test("SVG paths are well formed", () => {
  assert.strictEqual(M.strokeSvg([{ x: 0, y: 0 }]), "")
  assert.match(M.strokeSvg([{ x: 0, y: 0 }, { x: 10, y: 10 }]), /^M 0 0 Q 0 0 5 5 L 10 10$/)
  const b = { x: 10, y: 10, width: 100, height: 50 }
  assert.match(M.scrimSvg(b, 1920, 1080), /^M 0 0 H 1920 V 1080 H 0 Z M /)
  assert.strictEqual(M.scrimSvg(null, 10, 10), "M 0 0 H 10 V 10 H 0 Z")
  assert.ok(!/NaN|undefined/.test(M.cornersSvg(b)))
})

test("normalizeConfig accepts known values and sanitises the rest", () => {
  const cfg = M.normalizeConfig({ engine: "BRAVE", ocrLang: "eng+deu; rm -rf", instantSearch: "true" })
  assert.deepStrictEqual(JSON.parse(JSON.stringify(cfg)), { engine: "brave", instantSearch: false, ocrLang: "eng+deurmrf" })
  assert.strictEqual(M.normalizeConfig({ engine: "evil" }).engine, "google")
  assert.strictEqual(M.normalizeConfig(null).ocrLang, "eng")
  assert.strictEqual(M.normalizeConfig({ ocrLang: "-l" }).ocrLang, "l")
})

test("searchUrl encodes the query and falls back to Google", () => {
  assert.strictEqual(M.searchUrl("evil", "a&b c"), "https://www.google.com/search?q=a%26b%20c")
  assert.strictEqual(M.searchUrl("duckduckgo", "x"), "https://duckduckgo.com/?q=x")
})

test("isHttpUrl only accepts plain http(s) links", () => {
  const cases = [
    ["https://example.com/a?b=c", true],
    ["http://x.y", true],
    ["javascript:alert(1)", false],
    ["file:///etc/passwd", false],
    ["https://a b", false],
    ["https://\"onerror", false],
    ["https://ok.com/<script>", false],
    ["--exec", false],
  ]
  for (const [url, ok] of cases) assert.strictEqual(M.isHttpUrl(url), ok, url)
})

test("preview strips markup, flattens and quotes", () => {
  assert.strictEqual(M.preview("<img src=x>  hello\n\nworld"), "“img src=x hello world”")
  assert.strictEqual(M.preview("--exec").startsWith("“"), true)
})

test("ocrFromTsv drops background noise around real text", () => {
  const raw = tsv([
    ["1", "1", "1", "52.7", ">»"], ["1", "1", "1", "75.1", "rd"],
    ["1", "1", "2", "62.2", "A"],
    ["1", "1", "3", "7.1", "f/"],
    ["2", "1", "1", "84.7", "®"], ["2", "1", "1", "88.9", "Ask"], ["2", "1", "1", "96.3", "anything,"],
    ["2", "1", "1", "96.7", "find"], ["2", "1", "1", "92.2", "anything..."],
    ["4", "1", "1", "12.0", "Sh"],
  ])
  assert.strictEqual(M.ocrFromTsv(raw), "Ask anything, find anything...")
})

test("ocrFromTsv keeps code, brackets and indentation", () => {
  const raw = tsv([
    ["1", "1", "1", "91.6", "function", 0, 80], ["1", "1", "1", "93.2", "{", 90, 10],
    ["1", "1", "2", "93.2", "return", 20, 60], ["1", "1", "2", "89.5", "x;", 90, 20],
    ["1", "2", "1", "40.4", "}", 0, 10],
  ])
  assert.strictEqual(M.ocrFromTsv(raw), "function {\n  return x;\n}")
})

test("ocrFromTsv keeps a short confident word and handles empty input", () => {
  assert.strictEqual(M.ocrFromTsv(tsv([["1", "1", "1", "96.2", "Settings"]])), "Settings")
  assert.strictEqual(M.ocrFromTsv(tsv([["1", "1", "1", "90", "OK"]])), "OK")
  assert.strictEqual(M.ocrFromTsv(""), "")
  assert.strictEqual(M.ocrFromTsv("garbage"), "")
})

console.log(`\n${passed} tests passed`)
