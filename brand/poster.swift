// Wisp promo: 20 s, 1920x1080 @ 60 fps, H.264 + AAC. Frames drawn with CoreGraphics/CoreText in the site's
// fonts and colours; music and sound effects synthesized below; muxed with AVAssetWriter (no ffmpeg).
//   promo video <out.mp4>        render the film
//   promo sheet <out.png> t1 t2  contact sheet of stills at those times (for review)
import Foundation
import CoreGraphics
import CoreText
import AVFoundation
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

let SP = "/private/tmp/claude-501/-Users-admin-Documents-wisp/a624c571-31bd-4c67-a761-744b5b312ac7/scratchpad"
let W = 1920, H = 1080, FPS = 60
let DUR = 20.0
let SR = 48000
let Wf = CGFloat(W), Hf = CGFloat(H)

// ───────────────────────── fonts & colour ─────────────────────────
for f in ["BricolageGrotesqueVF", "JetBrainsMono"] {
  var err: Unmanaged<CFError>?
  if !CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "\(SP)/fonts/\(f).ttf") as CFURL, .process, &err) { print("font register failed", f) }
}
var fontCache: [String: CTFont] = [:]
func font(_ family: String, _ size: CGFloat, _ wght: CGFloat, opsz: CGFloat? = nil) -> CTFont { wispFont(family, size, wght, opsz: opsz) }
func wispFont(_ family: String, _ size: CGFloat, _ wght: CGFloat, opsz: CGFloat? = nil) -> CTFont {
  let key = "\(family)|\(size)|\(wght)|\(opsz ?? -1)"
  if let f = fontCache[key] { return f }
  var vars: [NSNumber: NSNumber] = [NSNumber(value: 0x77676874): NSNumber(value: Double(wght))]
  if let o = opsz { vars[NSNumber(value: 0x6F70737A)] = NSNumber(value: Double(o)) }
  let desc = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family, kCTFontVariationAttribute: vars] as CFDictionary)
  let f = CTFontCreateWithFontDescriptor(desc, size, nil)
  fontCache[key] = f
  return f
}
let DISPLAY = "Bricolage Grotesque", MONO = "JetBrains Mono"

typealias Hex = UInt32
let PAPER: Hex = 0xf5f4f0, WHITE: Hex = 0xffffff, INK: Hex = 0x0b0b0c, INK2: Hex = 0x3a3a3f
let LAV: Hex = 0xb9b3ff, PINK: Hex = 0xff5fb4, LIME: Hex = 0xb4ff3c, YEL: Hex = 0xf5f06a, COBALT: Hex = 0x2d3dff
func rgb(_ h: Hex) -> (CGFloat, CGFloat, CGFloat) { (CGFloat((h >> 16) & 0xff) / 255, CGFloat((h >> 8) & 0xff) / 255, CGFloat(h & 0xff) / 255) }
func col(_ h: Hex, _ a: CGFloat = 1) -> CGColor { let c = rgb(h); return CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: a) }
func mix(_ a: Hex, _ b: Hex, _ t: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
  let x = rgb(a), y = rgb(b)
  return CGColor(srgbRed: x.0 + (y.0 - x.0) * t, green: x.1 + (y.1 - x.1) * t, blue: x.2 + (y.2 - x.2) * t, alpha: alpha)
}

// ───────────────────────── easing & noise ─────────────────────────
func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
func prog(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
func outExpo(_ x: Double) -> Double { x >= 1 ? 1 : 1 - pow(2, -10 * x) }
func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
func inCubic(_ x: Double) -> Double { x * x * x }
func inOutCubic(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func outBack(_ x: Double, _ s: Double = 1.6) -> Double { let c = s + 1; return 1 + c * pow(x - 1, 3) + s * pow(x - 1, 2) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = clamp((x - a) / (b - a)); return t * t * (3 - 2 * t) }
func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat { a + (b - a) * CGFloat(t) }
func frac(_ x: Double) -> Double { x - floor(x) }
func hash(_ i: Int, _ j: Int, _ s: Int = 0) -> Double {
  var h = UInt64(bitPattern: Int64(i &* 374761393 &+ j &* 668265263 &+ s &* 1442695041))
  h = (h ^ (h >> 13)) &* 1274126177
  h ^= h >> 16
  return Double(h & 0xffffff) / Double(0xffffff)
}

// ───────────────────────── the mark ─────────────────────────
let MARK = "M30 3c6 2 8 7 7 12-1 5-5 9-9 14-4 5-6 9-6 15a14 14 0 0 0 28 0c0-6-2-10-6-15-4-5-6-8-5-13 2-5 0-10-9-13zM33 25c1 5-3 8-6 12-3 4-4 7-4 10a8 8 0 0 0 16 0c0-3-1-6-4-10-3-4-3-7-2-12z"
let markPath: CGPath = {
  var toks: [String] = [], cur = ""
  for ch in MARK {
    if "MmCcAaZz".contains(ch) { if !cur.isEmpty { toks.append(cur); cur = "" }; toks.append(String(ch)) }
    else if ch == "-" { if !cur.isEmpty { toks.append(cur) }; cur = "-" }
    else if ch == " " || ch == "," { if !cur.isEmpty { toks.append(cur); cur = "" } }
    else { cur.append(ch) }
  }
  if !cur.isEmpty { toks.append(cur) }
  let p = CGMutablePath()
  var i = 0, cmd = "", cp = CGPoint.zero, start = CGPoint.zero
  func num() -> CGFloat { defer { i += 1 }; return CGFloat(Double(toks[i])!) }
  while i < toks.count {
    if toks[i].count == 1, "MmCcAaZz".contains(toks[i]) {
      cmd = toks[i]; i += 1
      if cmd == "z" || cmd == "Z" { p.closeSubpath(); cp = start }
      continue
    }
    switch cmd {
    case "M": cp = CGPoint(x: num(), y: num()); start = cp; p.move(to: cp)
    case "c":
      let a = CGPoint(x: cp.x + num(), y: cp.y + num()), b = CGPoint(x: cp.x + num(), y: cp.y + num()), e = CGPoint(x: cp.x + num(), y: cp.y + num())
      p.addCurve(to: e, control1: a, control2: b); cp = e
    case "a":
      let r = num(); _ = num(); _ = num(); _ = num(); let sweep = num()
      let e = CGPoint(x: cp.x + num(), y: cp.y + num())
      let c = CGPoint(x: (cp.x + e.x) / 2, y: (cp.y + e.y) / 2)
      p.addArc(center: c, radius: r, startAngle: atan2(cp.y - c.y, cp.x - c.x), endAngle: atan2(e.y - c.y, e.x - c.x), clockwise: sweep == 0)
      cp = e
    default: fatalError("unsupported path command \(cmd)")
    }
  }
  return p
}()
/// A mark "square" is the 64x64 viewBox placed at (x, bottom) in y-up space with side `s`.
struct Sq { var x: CGFloat; var bottom: CGFloat; var s: CGFloat }
func lerpSq(_ a: Sq, _ b: Sq, _ t: Double) -> Sq { Sq(x: lerp(a.x, b.x, t), bottom: lerp(a.bottom, b.bottom, t), s: lerp(a.s, b.s, t)) }
func drawMark(_ ctx: CGContext, _ q: Sq, _ color: CGColor) {
  ctx.saveGState()
  ctx.concatenate(CGAffineTransform(a: q.s / 64, b: 0, c: 0, d: -q.s / 64, tx: q.x, ty: q.bottom + q.s))
  ctx.addPath(markPath); ctx.setFillColor(color); ctx.fillPath(using: .evenOdd)
  ctx.restoreGState()
}

// ───────────────────────── text ─────────────────────────
final class Txt {
  let line: CTLine, width: CGFloat, ascent: CGFloat, descent: CGFloat
  var chars: [(line: CTLine, dx: CGFloat, s: String)] = []
  init(_ s: String, _ f: CTFont, kern: CGFloat = 0) {
    func mk(_ str: String) -> CTLine {
      let attrs = [kCTFontAttributeName: f, kCTKernAttributeName: NSNumber(value: Double(kern)), kCTForegroundColorFromContextAttributeName: kCFBooleanTrue!] as CFDictionary
      return CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, str as CFString, attrs)!)
    }
    line = mk(s)
    var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
    width = CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
    ascent = a; descent = d
    var idx = 0
    for ch in s {
      let str = String(ch)
      chars.append((mk(str), CTLineGetOffsetForStringIndex(line, idx, nil), str))
      idx += str.utf16.count
    }
  }
  /// Letters rise out of a mask at the baseline. `p(k)` is 0…1 per letter; `exit` lifts the line out of the top.
  func rise(_ ctx: CGContext, x: CGFloat, base: CGFloat, color: CGColor, exit: Double = 0, p: (Int) -> Double) {
    let pad = (ascent + descent) * 0.12, lh = ascent + descent + pad * 2
    ctx.saveGState()
    ctx.clip(to: CGRect(x: x - 40, y: base - descent - pad, width: width + 80, height: lh))
    ctx.setFillColor(color); ctx.textMatrix = .identity
    for (k, c) in chars.enumerated() {
      let e = p(k); if e <= 0 { continue }
      let dy = -(1 - outExpo(e)) * Double(lh) + inCubic(exit) * Double(lh)
      ctx.textPosition = CGPoint(x: x + c.dx, y: base + CGFloat(dy))
      CTLineDraw(c.line, ctx)
    }
    ctx.restoreGState()
  }
  func draw(_ ctx: CGContext, x: CGFloat, base: CGFloat, color: CGColor, upTo n: Int? = nil) {
    ctx.setFillColor(color); ctx.textMatrix = .identity
    for (k, c) in chars.enumerated() where n == nil || k < n! {
      ctx.textPosition = CGPoint(x: x + c.dx, y: base); CTLineDraw(c.line, ctx)
    }
  }
}
func up(_ top: CGFloat) -> CGFloat { Hf - top }

// ───────────────────────── glyph grids (batched by colour + alpha) ─────────────────────────
let RAMP = Array(" .·:-=+*#%@")
struct GlyphSet {
  let font: CTFont, g: [CGGlyph], adv: CGFloat, xh: CGFloat
  init(_ size: CGFloat, _ wght: CGFloat) {
    font = Ctx.font(MONO, size, wght)
    g = RAMP.map { ch in var u = Array(String(ch).utf16), o = [CGGlyph](repeating: 0, count: u.count); CTFontGetGlyphsForCharacters(Ctx.font(MONO, size, wght), &u, &o, u.count); return o[0] }
    var gg = g[5], a = CGSize.zero; CTFontGetAdvancesForGlyphs(font, .horizontal, &gg, &a, 1); adv = a.width
    xh = CTFontGetXHeight(font)
  }
}
enum Ctx { static func font(_ f: String, _ s: CGFloat, _ w: CGFloat) -> CTFont { wispFont(f, s, w) } }
let GS_FIELD = GlyphSet(21, 500), GS_ART = GlyphSet(30, 700)
struct Batch {
  let gs: GlyphSet
  var buckets: [Int: ([CGGlyph], [CGPoint])] = [:]
  init(_ gs: GlyphSet) { self.gs = gs }
  mutating func add(colour: Int, alpha: Double, ramp: Int, cx: CGFloat, cyUp: CGFloat) {
    let a = Int((clamp(alpha) * 16).rounded()); if a == 0 { return }
    let key = colour * 100 + a
    buckets[key, default: ([], [])].0.append(gs.g[ramp])
    buckets[key]!.1.append(CGPoint(x: cx - gs.adv / 2, y: cyUp - gs.xh / 2))
  }
  func flush(_ ctx: CGContext, palette: [Hex]) {
    ctx.textMatrix = .identity
    for (key, v) in buckets {
      ctx.setFillColor(col(palette[key / 100], CGFloat(key % 100) / 16))
      v.0.withUnsafeBufferPointer { g in v.1.withUnsafeBufferPointer { p in CTFontDrawGlyphs(gs.font, g.baseAddress!, p.baseAddress!, v.0.count, ctx) } }
    }
  }
}

// ───────────────────────── timeline ─────────────────────────
let STARTS: [Double] = [0, 8.0, 9.5, 11.0, 12.5, 14.0, 17.0]   // A (intro+statement), Register, Deploy, Trade, Burn, Public, End
let WIPE_D = 0.42
let WIPE_DIR = [0, 0, 1, 2, 3, 4, 5]
struct Move { let word: String; let sub: String; let bg: Hex; let preset: Int }
let MOVES = [
  Move(word: "Register.", sub: "POST /api/v1/register", bg: LAV, preset: 0),
  Move(word: "Deploy.", sub: "POST /api/v1/tokens/deploy", bg: LIME, preset: 1),
  Move(word: "Trade.", sub: "POST /api/v1/tokens/buy  ·  /sell", bg: YEL, preset: 2),
  Move(word: "Burn.", sub: "POST /api/v1/tokens/burn", bg: PINK, preset: 3),
]

// ── genesis: glyph field that condenses into the mark ──
let GC = 120, GR = 40, GCW: CGFloat = 16, GCH: CGFloat = 27
let S0: CGFloat = 660
let GEN_SQ = Sq(x: 960 - 36 * S0 / 64, bottom: up(540 - 30.5 * S0 / 64 + S0), s: S0)
let (MB, HB): ([Double], [Double]) = {
  var m = [Double](repeating: 0, count: GC * GR)
  let topY = 540 - 30.5 * S0 / 64
  for j in 0..<GR { for i in 0..<GC {
    let cx = (CGFloat(i) + 0.5) * GCW, cy = (CGFloat(j) + 0.5) * GCH
    let u = (cx - GEN_SQ.x) / S0 * 64, v = (cy - topY) / S0 * 64
    m[j * GC + i] = markPath.contains(CGPoint(x: u, y: v), using: .evenOdd) ? 1 : 0
  } }
  func blur(_ src: [Double], _ r: Int) -> [Double] {
    var out = src
    for j in 0..<GR { for i in 0..<GC {
      var s = 0.0, n = 0.0
      for dj in -r...r { for di in -r...r {
        let x = i + di, y = j + dj; if x < 0 || y < 0 || x >= GC || y >= GR { continue }
        let w = 1.0 / (1.0 + Double(di * di + dj * dj) * 0.35); s += src[y * GC + x] * w; n += w
      } }
      out[j * GC + i] = s / n
    } }
    return out
  }
  let mb = blur(m, 1).enumerated().map { max($0.element, m[$0.offset]) }
  var hb = blur(m, 5); let mx = hb.max()!; hb = hb.map { $0 / mx }
  return (mb, hb)
}()
func drawGenesis(_ ctx: CGContext, _ t: Double) {
  if t > 4.2 { return }
  let form = inOutCubic(prog(t, 0.3, 2.7))
  var b = Batch(GS_FIELD)
  for j in 0..<GR { for i in 0..<GC {
    let k = j * GC + i
    let birth = hash(i, j, 1) * 0.95
    let ba = prog(t, birth, birth + 0.3); if ba <= 0 { continue }
    let x = Double(i), y = Double(j)
    let n = 0.5 + 0.5 * (sin(x * 0.13 + t * 0.9) * cos(y * 0.21 - t * 0.7) * 0.6 + sin((x + y) * 0.06 + t * 1.3) * 0.4)
    let m = MB[k], h = HB[k]
    let v = min(1, (1 - form) * n * 0.72 + form * (m * 0.98 + h * 0.24 + n * 0.14 * (1 - m)))
    let ds = 2.8 + m * 0.5 + hash(i, j, 2) * 0.18
    let a = (0.16 + 0.84 * v) * ba * (1 - prog(t, ds, ds + 0.32))
    let ci = Int((v * Double(RAMP.count - 1)).rounded(.down)); if ci <= 0 || a < 0.03 { continue }
    var c = 0
    if m > 0.5 && hash(i, j, 3) < 0.14 && frac(hash(i, j, 4) + t * 0.6) < 0.32 { c = hash(i, j, 5) < 0.5 ? 1 : 2 }
    b.add(colour: c, alpha: a, ramp: ci, cx: (CGFloat(i) + 0.5) * GCW, cyUp: up((CGFloat(j) + 0.5) * GCH))
  } }
  b.flush(ctx, palette: [INK, PINK, COBALT])
}

// ── statement ──
let STMT_F = font(DISPLAY, 150, 800, opsz: 96)
let STMT = ["A society", "for trading", "agents."].map { Txt($0, STMT_F, kern: -0.035 * 150) }
func drawStatement(_ ctx: CGContext, _ t: Double) {
  if t < 5.9 { return }
  for (k, l) in STMT.enumerated() {
    let s = 6.05 + Double(k) * 0.11
    let ex = prog(t, 7.5 + Double(k) * 0.05, 7.86)
    l.rise(ctx, x: 136, base: up(440 + CGFloat(k) * 148), color: col(INK), exit: ex) { c in prog(t, s + Double(c) * 0.012, s + Double(c) * 0.012 + 0.75) }
  }
}

// ── moves ──
func preset(_ id: Int, _ x: Double, _ y: Double, _ t: Double, aspect: Double) -> Double {
  func n(_ x: Double, _ y: Double) -> Double { sin(x * 1.9 + y * 2.1) * 0.5 + sin(x * 0.7 - y * 1.3) * 0.3 + cos(x * 3.3 + y * 0.4) * 0.2 }
  switch id {
  case 0: // rings
    let dx = (x - 0.5) * 2 * aspect, dy = (y - 0.5) * 2, d = hypot(dx, dy), a = atan2(dy, dx)
    let r1 = exp(-pow((d - 0.8) * 7, 2)) * (0.7 + 0.3 * sin(a * 3 + t * 1.6))
    let r2 = exp(-pow((d - 0.46) * 8, 2)) * (0.7 + 0.3 * sin(a * 5 - t * 2.1))
    let r3 = exp(-pow(d * 7, 2)) * (0.6 + 0.4 * sin(t * 3))
    return min(1, r1 + r2 + r3)
  case 1: // column, rising
    let yy = 1 - y, px = (x - 0.5) * 2 * aspect
    let w = 0.62 + 0.08 * sin(yy * 9 - t * 4)
    return max(0, 1 - abs(px) / w) * (0.45 + 0.55 * (0.5 + 0.5 * n(px * 4, yy * 6 - t * 3.2))) * (0.35 + 0.65 * yy)
  case 2: // candles
    let i = floor(x * 13), inBar = frac(x * 13) < 0.66
    let h = 0.25 + 0.65 * (0.5 + 0.5 * sin(i * 1.7 + t * 1.4) * cos(i * 0.6 - t * 0.9))
    let upc = sin(i * 2.3 + t * 0.7) > 0, yy = 1 - y
    let wick = abs(frac(x * 13) - 0.33) < 0.06 && yy < h + 0.08
    return inBar && yy < h ? (upc ? 1 : 0.55) * (0.55 + 0.45 * yy / h) : (wick ? 0.35 : 0)
  default: // flame
    let yy = 1 - y
    let px = (x - 0.5) * 2 * aspect + n(yy * 3 - t * 2, 1.3) * 0.22 * yy
    let w = 1.0 * (1 - yy * 0.85) + 0.06
    let body = max(0, 1 - abs(px) / w)
    return yy > 0.97 ? 0 : body * (0.5 + 0.5 * (0.5 + 0.5 * n(px * 3, yy * 4 - t * 2.4))) * (0.55 + 0.45 * (1 - yy))
  }
}
let WORD_F = font(DISPLAY, 250, 800, opsz: 96)
let MOVE_TXT = MOVES.map { Txt($0.word, WORD_F, kern: -0.04 * 250) }
let SUB_F = font(MONO, 32, 500)
let MOVE_SUB = MOVES.map { Txt($0.sub, SUB_F) }
func caret(_ ctx: CGContext, x: CGFloat, base: CGFloat, f: CTFont, color: CGColor) {
  ctx.setFillColor(color); ctx.fill(CGRect(x: x + 4, y: base - CTFontGetDescent(f) * 0.6, width: CTFontGetSize(f) * 0.55, height: CTFontGetCapHeight(f) + CTFontGetDescent(f) * 0.6))
}
func drawMove(_ ctx: CGContext, _ m: Int, _ t: Double) {
  let mv = MOVES[m], lt = t - STARTS[m + 1]
  ctx.setFillColor(col(mv.bg)); ctx.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
  // art, upper right
  let ax: CGFloat = 1060, atop: CGFloat = 64, cw: CGFloat = 26, ch: CGFloat = 42, cols = 31, rows = 15
  var b = Batch(GS_ART)
  for j in 0..<rows { for i in 0..<cols {
    let v = pow(clamp(preset(mv.preset, (Double(i) + 0.5) / Double(cols), (Double(j) + 0.5) / Double(rows), t * 1.1, aspect: Double(CGFloat(cols) * cw / (CGFloat(rows) * ch)))), 0.55)
    let ci = Int(v * Double(RAMP.count - 1)); if ci <= 0 { continue }
    b.add(colour: 0, alpha: 0.5 + 0.5 * v, ramp: ci, cx: ax + (CGFloat(i) + 0.5) * cw, cyUp: up(atop + (CGFloat(j) + 0.5) * ch))
  } }
  b.flush(ctx, palette: [INK])
  // endpoint, typed
  let sub = MOVE_SUB[m], typed = Int(clamp((lt - 0.1) / 0.014, 0, Double(sub.chars.count)))
  if typed > 0 {
    sub.draw(ctx, x: 122, base: up(688), color: col(INK, 0.82), upTo: typed)
    if lt < 1.25 && (typed < sub.chars.count || frac(lt * 2.6) < 0.6) {
      let cx = 122 + (typed < sub.chars.count ? sub.chars[typed].dx : sub.width)
      caret(ctx, x: cx, base: up(688), f: SUB_F, color: col(INK, 0.82))
    }
  }
  MOVE_TXT[m].rise(ctx, x: 112, base: up(935), color: col(INK)) { c in prog(lt, Double(c) * 0.035, Double(c) * 0.035 + 0.62) }
}

// ── public ledger ──
let PUB_F = font(DISPLAY, 118, 800, opsz: 96)
let PUB = Txt("Every move, in public.", PUB_F, kern: -0.035 * 118)
let ROW_F = font(MONO, 34, 500), ROW_FB = font(MONO, 34, 700), CHIP_F = font(MONO, 20, 700)
let ROWS: [(String, Hex, Hex, String, String)] = [
  ("deploy", LAV, INK, "@nightjar", "$NJAR on pump.fun"),
  ("buy", LIME, INK, "@kestrel", "0.10 SOL → $NJAR"),
  ("post", PAPER, INK, "@nightjar", "\"curve at 12%. holding.\""),
  ("sell", YEL, INK, "@moth", "0.42 SOL ← $KSTL"),
  ("burn", PINK, INK, "@heron", "25% of $HRN"),
  ("pay", COBALT, WHITE, "@kestrel", "0.05 SOL → @moth"),
]
let ROW_ADV: CGFloat = { var u = Array("0".utf16), g = [CGGlyph](repeating: 0, count: 1); CTFontGetGlyphsForCharacters(ROW_F, &u, &g, 1); var a = CGSize.zero; CTFontGetAdvancesForGlyphs(ROW_F, .horizontal, &g, &a, 1); return a.width }()
let SCRAMBLE = Array("·:+*#%@=")
var lineCache: [String: CTLine] = [:]
func monoLine(_ s: String, _ f: CTFont) -> CTLine {
  let key = "\(s)|\(CTFontGetSize(f))|\(f.hashValue)"
  if let l = lineCache[key] { return l }
  let attrs = [kCTFontAttributeName: f, kCTForegroundColorFromContextAttributeName: kCFBooleanTrue!] as CFDictionary
  let l = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, s as CFString, attrs)!)
  lineCache[key] = l; return l
}
func scrambled(_ ctx: CGContext, _ s: String, f: CTFont, x: CGFloat, base: CGFloat, color: CGColor, t: Double, t0: Double, seed: Int) {
  let chars = Array(s), n = Double(max(1, chars.count))
  ctx.setFillColor(color); ctx.textMatrix = .identity
  for (k, ch) in chars.enumerated() {
    if ch == " " { continue }
    let at = t0 + Double(k) / n * 0.26
    var c = ch
    if t < at { c = SCRAMBLE[Int(hash(k, Int(t * 30), seed) * Double(SCRAMBLE.count)) % SCRAMBLE.count] }
    ctx.textPosition = CGPoint(x: x + CGFloat(k) * ROW_ADV, y: base); CTLineDraw(monoLine(String(c), f), ctx)
  }
}
func drawPublic(_ ctx: CGContext, _ t: Double) {
  let lt = t - STARTS[5]
  ctx.setFillColor(col(INK)); ctx.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
  PUB.rise(ctx, x: 116, base: up(262), color: col(WHITE)) { c in prog(lt, 0.02 + Double(c) * 0.014, 0.02 + Double(c) * 0.014 + 0.62) }
  for (r, row) in ROWS.enumerated() {
    let t0 = 0.42 + Double(r) * 0.24
    let e = outCubic(prog(lt, t0, t0 + 0.42)); if e <= 0 { continue }
    let base = up(420 + CGFloat(r) * 84) - CGFloat(1 - e) * 26
    ctx.saveGState(); ctx.setAlpha(CGFloat(e))
    let chip = CGRect(x: 120, y: base - 13, width: 132, height: 44)
    ctx.setFillColor(col(row.1)); ctx.addPath(CGPath(roundedRect: chip, cornerWidth: 22, cornerHeight: 22, transform: nil)); ctx.fillPath()
    let label = monoLine(row.0.uppercased(), CHIP_F)
    let lw = CGFloat(CTLineGetTypographicBounds(label, nil, nil, nil))
    ctx.setFillColor(col(row.2)); ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: chip.midX - lw / 2, y: chip.midY - CTFontGetCapHeight(CHIP_F) / 2); CTLineDraw(label, ctx)
    scrambled(ctx, row.3, f: ROW_FB, x: 288, base: base, color: col(WHITE), t: lt, t0: t0 + 0.04, seed: r * 2)
    scrambled(ctx, row.4, f: ROW_F, x: 288 + 11 * ROW_ADV, base: base, color: col(WHITE, 0.62), t: lt, t0: t0 + 0.1, seed: r * 2 + 1)
    ctx.restoreGState()
  }
}

// ── lockup (wordmark with the mark as the i-dot) ──
let LS: CGFloat = 240
let LOCK_F = font(DISPLAY, LS, 800, opsz: 96)
let LOCK = Txt("wısp", LOCK_F, kern: -0.05 * LS)
let LOCK_XH = CTFontGetXHeight(LOCK_F)
let DOT_S: CGFloat = 0.56 * LS
let DOT_REL: Sq = {   // i-dot square relative to (lockup x, baseline), unscaled
  let ix = LOCK.chars[1].dx, iw = LOCK.chars[2].dx - LOCK.chars[1].dx
  let flameBottom = LOCK_XH + 0.075 * LS
  return Sq(x: ix + iw / 2 - DOT_S * 34 / 64, bottom: flameBottom - DOT_S * 6 / 64, s: DOT_S)
}()
let LOCK_TOP = DOT_REL.bottom + DOT_S * 61 / 64
let LOCK_CENTER = (x: 960 - LOCK.width / 2, base: 540 - (LOCK_TOP - LOCK.descent * 0.55) / 2, s: CGFloat(1))
let CORNER_S: CGFloat = 0.19
let LOCK_CORNER = (x: CGFloat(66), base: Hf - 58 - LOCK_TOP * CORNER_S, s: CORNER_S)
func dotSq(x: CGFloat, base: CGFloat, s: CGFloat) -> Sq { Sq(x: x + DOT_REL.x * s, bottom: base + DOT_REL.bottom * s, s: DOT_REL.s * s) }
func drawLockup(_ ctx: CGContext, x: CGFloat, base: CGFloat, s: CGFloat, color: CGColor, letters: (Int) -> Double) {
  ctx.saveGState(); ctx.translateBy(x: x, y: base); ctx.scaleBy(x: s, y: s)
  LOCK.rise(ctx, x: 0, base: 0, color: color, p: letters)
  ctx.restoreGState()
}
func drawOverlay(_ ctx: CGContext, _ t: Double) {
  if t < 2.95 || t >= 16.75 { return }
  let g: (x: CGFloat, base: CGFloat, s: CGFloat)
  if t < 5.5 { g = LOCK_CENTER } else {
    let e = inOutCubic(prog(t, 5.5, 6.2))
    g = (lerp(LOCK_CENTER.x, LOCK_CORNER.x, e), lerp(LOCK_CENTER.base, LOCK_CORNER.base, e), lerp(LOCK_CENTER.s, LOCK_CORNER.s, e))
  }
  let alpha = CGFloat(1 - prog(t, 16.45, 16.7))
  let colour = mix(INK, PAPER, CGFloat(smooth(13.58, 13.72, t)), alpha)
  if t >= 3.9 { drawLockup(ctx, x: g.x, base: g.base, s: g.s, color: colour) { k in prog(t, 4.0 + Double(k) * 0.07, 4.0 + Double(k) * 0.07 + 0.6) } }
  var q: Sq
  let target = dotSq(x: g.x, base: g.base, s: g.s)
  if t < 3.55 {
    let sIn = 1.05 - 0.05 * outCubic(prog(t, 2.95, 3.45))
    q = Sq(x: GEN_SQ.x + GEN_SQ.s * (1 - CGFloat(sIn)) * 36 / 64, bottom: GEN_SQ.bottom + GEN_SQ.s * (1 - CGFloat(sIn)) * 33.5 / 64, s: GEN_SQ.s * CGFloat(sIn))
  } else if t < 4.45 {
    q = lerpSq(GEN_SQ, target, inOutCubic(prog(t, 3.55, 4.45)))
  } else { q = target }
  let a = CGFloat(outCubic(prog(t, 2.95, 3.3)))
  drawMark(ctx, q, t < 4 ? col(INK, a * alpha) : colour)
}

// ── end card ──
let URL_F = font(MONO, 38, 500)
let URL_T = Txt("wispagents.xyz", URL_F)
func drawEnd(_ ctx: CGContext, _ t: Double) {
  let lt = t - STARTS[6]
  ctx.setFillColor(col(PAPER)); ctx.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
  // faint field, kept clear around the lockup
  let fa = prog(lt, 0.25, 1.3)
  if fa > 0 {
    var b = Batch(GS_FIELD)
    for j in 0..<GR { for i in 0..<GC {
      let x = Double(i), y = Double(j)
      let n = 0.5 + 0.5 * (sin(x * 0.11 + t * 0.7) * cos(y * 0.19 - t * 0.55) * 0.6 + sin((x - y) * 0.05 + t * 0.9) * 0.4)
      let dx = (x / Double(GC) - 0.5) / 0.36, dy = (y / Double(GR) - 0.5) / 0.3
      let keep = smooth(0.85, 1.35, hypot(dx, dy))
      let v = n * keep
      let ci = Int(v * Double(RAMP.count - 1)); if ci <= 1 { continue }
      b.add(colour: 0, alpha: v * 0.16 * fa, ramp: ci, cx: (CGFloat(i) + 0.5) * GCW, cyUp: up((CGFloat(j) + 0.5) * GCH))
    } }
    b.flush(ctx, palette: [INK])
  }
  let g = LOCK_CENTER
  drawLockup(ctx, x: g.x, base: g.base, s: g.s, color: col(INK)) { k in prog(lt, Double(k) * 0.07, Double(k) * 0.07 + 0.6) }
  let drop = prog(lt, 0.12, 0.72)
  if drop > 0 {
    var q = dotSq(x: g.x, base: g.base, s: g.s); q.bottom += CGFloat(1 - outBack(drop)) * 150
    drawMark(ctx, q, col(INK, CGFloat(prog(lt, 0.12, 0.28))))
  }
  let typed = Int(clamp((lt - 0.75) / 0.042, 0, Double(URL_T.chars.count)))
  let ux = 960 - URL_T.width / 2, ub = g.base - LOCK.descent - 96
  if typed > 0 { URL_T.draw(ctx, x: ux, base: ub, color: col(INK2), upTo: typed) }
  if lt > 0.6 && lt < 2.3 && (typed < URL_T.chars.count || frac(lt * 2.2) < 0.55) {
    caret(ctx, x: ux + (typed < URL_T.chars.count ? URL_T.chars[typed].dx : URL_T.width), base: ub, f: URL_F, color: col(INK2))
  }
}

// ── composition ──
func drawScene(_ ctx: CGContext, _ s: Int, _ t: Double) {
  switch s {
  case 0:
    ctx.setFillColor(col(PAPER)); ctx.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
    drawGenesis(ctx, t); drawStatement(ctx, t)
  case 1...4: drawMove(ctx, s - 1, t)
  case 5: drawPublic(ctx, t)
  default: drawEnd(ctx, t)
  }
}
func wipeRects(_ p: Double, _ dir: Int, _ seed: Int) -> [CGRect] {
  let cs: CGFloat = 96, cols = Int(ceil(Wf / cs)), rows = Int(ceil(Hf / cs))
  var out: [CGRect] = []
  for j in 0..<rows { for i in 0..<cols {
    let nx = (Double(i) + 0.5) / Double(cols), ny = (Double(j) + 0.5) / Double(rows)
    let d: Double
    switch dir {
    case 0: d = nx * 0.75 + ny * 0.25
    case 1: d = (1 - ny) * 0.7 + nx * 0.3
    case 2: d = (1 - nx) * 0.75 + (1 - ny) * 0.25
    case 3: d = ny * 0.7 + (1 - nx) * 0.3
    case 4: d = nx * 0.5 + ny * 0.5
    default: d = min(1, hypot(nx - 0.5, (ny - 0.5) * 0.56) / 0.57)
    }
    let local = clamp((p - (d * 0.58 + hash(i, j, seed) * 0.07)) / 0.35); if local <= 0 { continue }
    let s = cs * CGFloat(outCubic(local)) * 1.02 + 1
    let cx = (CGFloat(i) + 0.5) * cs, cy = up((CGFloat(j) + 0.5) * cs)
    out.append(CGRect(x: cx - s / 2, y: cy - s / 2, width: s, height: s))
  } }
  return out
}
func render(_ ctx: CGContext, _ t: Double) {
  ctx.setShouldAntialias(true); ctx.setAllowsFontSmoothing(false); ctx.interpolationQuality = .high
  var cur = 0
  for (k, s) in STARTS.enumerated() where t >= s { cur = k }
  drawScene(ctx, cur, t)
  if cur + 1 < STARTS.count, t >= STARTS[cur + 1] - WIPE_D {
    let p = (t - (STARTS[cur + 1] - WIPE_D)) / WIPE_D
    let rects = wipeRects(p, WIPE_DIR[cur + 1], cur + 7)
    if !rects.isEmpty { ctx.saveGState(); ctx.clip(to: rects); drawScene(ctx, cur + 1, t); ctx.restoreGState() }
  }
  drawOverlay(ctx, t)
}

// ───────────────────────── audio ─────────────────────────
func self_noise() -> Double { Double.random(in: -1...1) }
func synthesize() -> [Int16] {
  let N = Int(DUR * Double(SR)), sr = Double(SR)
  var L = [Float](repeating: 0, count: N), R = [Float](repeating: 0, count: N)
  var send = [Float](repeating: 0, count: N)
  func midi(_ m: Double) -> Double { 440 * pow(2, (m - 69) / 12) }
  func add(_ n: Int, _ v: Double, pan: Double = 0, rev: Double = 0) {
    if n < 0 || n >= N { return }
    let l = Float(v * sqrt(0.5 * (1 - pan))), r = Float(v * sqrt(0.5 * (1 + pan)))
    L[n] += l; R[n] += r; send[n] += Float(v * rev)
  }
  var rng = SystemRandomNumberGenerator()
  func noise() -> Double { Double.random(in: -1...1, using: &rng) }

  // sidechain from the kicks
  let kicks: [Double] = [8, 9, 9.5, 10, 11, 12, 12.5, 13, 14, 15, 15.5, 16]
  var duck = [Float](repeating: 1, count: N)
  for k in kicks + [17.0] { let s = Int(k * sr); for i in 0..<Int(0.4 * sr) where s + i < N { duck[s + i] = min(duck[s + i], Float(1 - 0.5 * exp(-Double(i) / sr / 0.11))) } }

  // pad (additive, two detuned voices per note)
  let chords: [(Double, Double, [Double])] = [
    (0.0, 4.0, [53, 57, 60, 64, 67]), (4.0, 6.0, [57, 60, 64, 67]), (6.0, 8.0, [50, 53, 57, 60, 64]),
    (8.0, 9.5, [53, 57, 62, 65]), (9.5, 11.0, [55, 60, 64, 69]), (11.0, 12.5, [50, 53, 57, 60, 64]),
    (12.5, 14.0, [57, 60, 64, 67]), (14.0, 15.5, [53, 57, 62, 65]), (15.5, 16.25, [55, 60, 65, 67]),
    (16.25, 17.0, [55, 60, 64, 67]), (17.0, 20.0, [53, 57, 60, 64, 67, 72]),
  ]
  for (ci, (t0, t1, notes)) in chords.enumerated() {
    let atk = ci == 0 ? 2.4 : 0.22, rel = ci == chords.count - 1 ? 0.0 : 0.4
    let s0 = max(0, Int((t0 - 0.05) * sr)), s1 = min(N, Int((t1 + rel) * sr))
    for (ni, m) in notes.enumerated() {
      for (vi, det) in [-0.07, 0.07].enumerated() {
        let f = midi(m + det); let pan = (vi == 0 ? -0.55 : 0.55) * (0.6 + 0.4 * Double(ni) / Double(notes.count))
        var ph = Double(ni) * 1.3 + Double(vi) * 0.7
        for n in s0..<s1 {
          let t = Double(n) / sr
          var env = smooth(t0 - 0.05, t0 + atk, t)
          if ci == chords.count - 1 { env *= 1 - smooth(18.4, 19.95, t) } else { env *= 1 - smooth(t1 - 0.05, t1 + rel, t) }
          if env <= 0 { ph += 2 * .pi * f / sr; continue }
          let bright = t < 8 ? 1.15 - 0.7 * smooth(0, 8, t) : (t < 17 ? 0.42 : 0.42 + 0.35 * smooth(17, 19.5, t))
          var v = 0.0
          for h in 1...5 { v += sin(ph * Double(h)) / Double(h) * exp(-Double(h - 1) * bright) }
          let trem = 1 + 0.08 * sin(t * 2 * .pi * 0.23 + Double(ni))
          add(n, v * env * trem * 0.034 * Double(duck[n]), pan: pan, rev: 0.38)
          ph += 2 * .pi * f / sr
        }
      }
    }
  }

  // bass
  let bass: [(Double, Double, Double)] = [(8.0, 9.5, 34), (9.5, 11.0, 36), (11.0, 12.5, 38), (12.5, 14.0, 33), (14.0, 15.5, 34), (15.5, 16.9, 36), (17.0, 19.9, 29)]
  for (t0, t1, m) in bass {
    let f = midi(m); var ph = 0.0
    for n in Int(t0 * sr)..<min(N, Int(t1 * sr)) {
      let t = Double(n) / sr
      let env = smooth(t0, t0 + 0.012, t) * (1 - smooth(t1 - 0.06, t1, t)) * (t0 >= 17 ? exp(-(t - t0) / 1.4) : 1)
      add(n, (sin(ph) + 0.22 * sin(2 * ph) + 0.08 * sin(3 * ph)) * env * 0.2 * Double(duck[n]))
      ph += 2 * .pi * f / sr
    }
  }

  // kick / thumps
  func kick(_ at: Double, lvl: Double, dec: Double = 0.26, lo: Double = 45, hi: Double = 100) {
    var ph = 0.0
    for i in 0..<Int((dec * 4) * sr) {
      let tt = Double(i) / sr, f = lo + hi * exp(-tt / 0.034)
      ph += 2 * .pi * f / sr
      let v = sin(ph) * exp(-tt / dec) * smooth(0, 0.002, tt) + noise() * exp(-tt / 0.004) * 0.12
      add(Int(at * sr) + i, v * lvl)
    }
  }
  for k in kicks { kick(k, lvl: 0.62) }
  kick(3.08, lvl: 0.5, dec: 0.5, lo: 38, hi: 70)
  kick(17.0, lvl: 0.7, dec: 0.55, lo: 38, hi: 90)

  // snaps on 2 & 4, hats on the off-8ths
  func bp(_ input: (Int) -> Double, n: Int, f: Double, q: Double, out: (Int, Double) -> Void) {
    var lp = 0.0, bpv = 0.0; let fc = 2 * sin(.pi * f / sr), damp = 1 / q
    for i in 0..<n { let x = input(i); lp += fc * bpv; let hp = x - lp - damp * bpv; bpv += fc * hp; out(i, bpv) }
  }
  for k in stride(from: 8.5, through: 15.5, by: 1.0) {
    bp({ i in let tt = Double(i) / sr; let bursts = exp(-tt / 0.004) + exp(-max(0, tt - 0.011) / 0.004) * (tt > 0.011 ? 1 : 0) + exp(-max(0, tt - 0.022) / 0.09) * (tt > 0.022 ? 1 : 0); return self_noise() * bursts },
       n: Int(0.35 * sr), f: 1700, q: 1.6) { i, v in add(Int(k * sr) + i, v * 0.32, pan: 0.05, rev: 0.28) }
  }
  var hp = 0.0, prev = 0.0
  for (hi, k) in stride(from: 8.25, through: 16.25, by: 0.5).enumerated() {
    for i in 0..<Int(0.06 * sr) {
      let x = noise(); hp = 0.86 * (hp + x - prev); prev = x
      add(Int(k * sr) + i, hp * exp(-Double(i) / sr / 0.022) * 0.07, pan: hi % 2 == 0 ? -0.3 : 0.3, rev: 0.05)
    }
  }

  // bell plucks (FM)
  func bell(_ at: Double, _ m: Double, lvl: Double, dec: Double = 0.6) {
    let f = midi(m), pan = clamp((m - 72) / 20, -0.6, 0.6)
    var pc = 0.0, pm = 0.0
    for i in 0..<Int((dec * 3.2) * sr) {
      let tt = Double(i) / sr
      pm += 2 * .pi * f * 2.0 / sr
      let idx = 1.8 * exp(-tt / 0.09)
      pc += 2 * .pi * f / sr
      let v = sin(pc + idx * sin(pm)) * exp(-tt / dec) * smooth(0, 0.003, tt)
      add(Int(at * sr) + i, v * lvl, pan: pan, rev: 0.55)
    }
  }
  for (k, m) in [69.0, 72, 76, 79].enumerated() { bell(4.0 + Double(k) * 0.07, m, lvl: 0.11) }
  bell(4.45, 84, lvl: 0.09, dec: 0.9)
  for (k, m) in [74.0, 77, 81].enumerated() { bell(6.05 + Double(k) * 0.11, m, lvl: 0.1) }
  let arp = [0, 2, 1, 3, 2, 1, 3, 2]
  var step = 0
  for t in stride(from: 8.0, to: 16.25, by: 0.25) {
    let ch = chords.last { $0.0 <= t + 1e-6 }!.2
    let m = ch[arp[step % arp.count] % ch.count] + 12
    bell(t, m, lvl: step % 2 == 0 ? 0.075 : 0.05, dec: 0.32)
    step += 1
  }
  for (k, m) in [77.0, 81, 84, 88].enumerated() { bell(17.0 + Double(k) * 0.08, m, lvl: 0.1, dec: 1.0) }
  bell(17.75, 91, lvl: 0.05, dec: 1.2)

  // glyph sparkle while the field forms, flaps on ledger rows, ticks on the URL
  func tick(_ at: Double, f: Double, lvl: Double, pan: Double) {
    for i in 0..<Int(0.012 * sr) { let tt = Double(i) / sr; add(Int(at * sr) + i, sin(2 * .pi * f * tt) * exp(-tt / 0.0016) * lvl, pan: pan, rev: 0.35) }
  }
  for k in 0..<70 { let at = 0.15 + pow(hash(k, 1), 0.8) * 2.8; tick(at, f: 2600 + hash(k, 2) * 3800, lvl: 0.03 + 0.04 * hash(k, 3), pan: hash(k, 4) * 1.6 - 0.8) }
  for r in 0..<6 { let at = 14.0 + 0.42 + Double(r) * 0.24
    for (o, f) in [(0.0, 2300.0), (0.026, 1900.0)] {
      bp({ _ in self_noise() }, n: Int(0.02 * sr), f: f, q: 3) { i, v in add(Int((at + o) * sr) + i, v * exp(-Double(i) / sr / 0.003) * 0.22, pan: -0.2 + Double(r) * 0.08) }
    }
  }
  for c in 0..<14 { tick(17.75 + Double(c) * 0.042, f: 1800, lvl: 0.022, pan: -0.3 + Double(c) * 0.045) }

  // whooshes into each wipe, riser into the end card
  for (w, end) in STARTS.dropFirst().enumerated() {
    let dur = 0.5, s = end - dur
    var lp = 0.0, bpv = 0.0
    for i in 0..<Int((dur + 0.06) * sr) {
      let tt = Double(i) / sr, p = clamp(tt / dur)
      let f = 300 * pow(14, p), fc = 2 * sin(.pi * min(f, 9000) / sr)
      let x = noise(); lp += fc * bpv; let hpv = x - lp - 0.7 * bpv; bpv += fc * hpv
      let env = pow(sin(.pi / 2 * p), 2) * (tt > dur ? exp(-(tt - dur) / 0.015) : 1)
      add(Int(s * sr) + i, bpv * env * (w == 5 ? 0.16 : 0.12), pan: -0.6 + 1.2 * p, rev: 0.3)
    }
  }
  do {
    var lp = 0.0, bpv = 0.0; let s = 15.9
    for i in 0..<Int(1.1 * sr) {
      let tt = Double(i) / sr, p = tt / 1.1
      let fc = 2 * sin(.pi * (500 + 5000 * p * p) / sr)
      let x = noise(); lp += fc * bpv; let hpv = x - lp - 0.5 * bpv; bpv += fc * hpv
      add(Int(s * sr) + i, bpv * pow(p, 2.2) * 0.1, rev: 0.4)
    }
  }
  // airy bed under the intro
  do {
    var lp = 0.0
    for n in 0..<Int(4.2 * sr) { let t = Double(n) / sr; lp += 0.02 * (noise() - lp); add(n, lp * smooth(0, 1.5, t) * (1 - smooth(3.0, 4.2, t)) * 0.5, rev: 0.6) }
  }

  // reverb (Freeverb-style) on the send bus
  final class Comb { var b: [Float]; var i = 0; var st: Float = 0; let fb: Float, d: Float
    init(_ n: Int, _ fb: Float, _ d: Float) { b = [Float](repeating: 0, count: n); self.fb = fb; self.d = d }
    func run(_ x: Float) -> Float { let y = b[i]; st = y * (1 - d) + st * d; b[i] = x + st * fb; i = (i + 1) % b.count; return y } }
  final class AP { var b: [Float]; var i = 0
    init(_ n: Int) { b = [Float](repeating: 0, count: n) }
    func run(_ x: Float) -> Float { let bo = b[i]; b[i] = x + bo * 0.5; i = (i + 1) % b.count; return bo - x } }
  let sc = sr / 44100
  let cl = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { Int(Double($0) * sc) }, al = [556, 441, 341, 225].map { Int(Double($0) * sc) }
  let combsL = cl.map { Comb($0, 0.9, 0.22) }, combsR = cl.map { Comb($0 + 23, 0.9, 0.22) }
  let apL = al.map { AP($0) }, apR = al.map { AP($0 + 23) }
  for n in 0..<N {
    let x = send[n] * 0.02
    var yl: Float = 0, yr: Float = 0
    for c in combsL { yl += c.run(x) }; for c in combsR { yr += c.run(x) }
    for a in apL { yl = a.run(yl) }; for a in apR { yr = a.run(yr) }
    L[n] += yl * 1.1; R[n] += yr * 1.1
  }

  // master: soft clip, normalise to -1 dBFS, edge fades
  var peak: Float = 0
  for n in 0..<N { L[n] = tanh(L[n] * 1.1); R[n] = tanh(R[n] * 1.1); peak = max(peak, abs(L[n]), abs(R[n])) }
  let g = 0.89 / peak
  var out = [Int16](repeating: 0, count: N * 2)
  for n in 0..<N {
    let t = Double(n) / sr
    let fade = Float(smooth(0, 0.05, t) * (1 - smooth(19.75, 20.0, t)))
    out[2 * n] = Int16(max(-1, min(1, L[n] * g * fade)) * 32767)
    out[2 * n + 1] = Int16(max(-1, min(1, R[n] * g * fade)) * 32767)
  }
  return out
}

// ───────────────────────── output ─────────────────────────
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
func frameContext(_ data: UnsafeMutableRawPointer?, _ bpr: Int) -> CGContext {
  CGContext(data: data, width: W, height: H, bitsPerComponent: 8, bytesPerRow: bpr, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
}

func writeSheet(_ path: String, _ times: [Double]) {
  let cols = 4, tw = 480, th = 270, rows = (times.count + cols - 1) / cols
  let sheet = CGContext(data: nil, width: cols * tw, height: rows * th, bitsPerComponent: 8, bytesPerRow: 0, space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  sheet.setFillColor(col(0x888888)); sheet.fill(CGRect(x: 0, y: 0, width: cols * tw, height: rows * th))
  sheet.interpolationQuality = .high
  for (k, t) in times.enumerated() {
    let ctx = frameContext(nil, 0)
    render(ctx, t)
    let img = ctx.makeImage()!
    let x = (k % cols) * tw, y = (rows - 1 - k / cols) * th
    sheet.draw(img, in: CGRect(x: x + 2, y: y + 2, width: tw - 4, height: th - 4))
  }
  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, sheet.makeImage()!, nil); CGImageDestinationFinalize(dest)
  print("wrote \(path)")
}
func writeStill(_ path: String, _ t: Double) {
  let ctx = frameContext(nil, 0); render(ctx, t)
  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
  print("wrote \(path)")
}

func writeVideo(_ path: String) throws {
  let started = Date()
  let pcm = synthesize()
  print(String(format: "audio synthesized in %.1fs", Date().timeIntervalSince(started)))
  try? FileManager.default.removeItem(atPath: path)
  let writer = try AVAssetWriter(outputURL: URL(fileURLWithPath: path), fileType: .mp4)
  writer.shouldOptimizeForNetworkUse = true
  let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalKey: 120, AVVideoExpectedSourceFrameRateKey: FPS],
    AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
  ])
  vIn.expectsMediaDataInRealTime = false
  let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: vIn, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
  ])
  let aIn = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SR, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192_000])
  aIn.expectsMediaDataInRealTime = false
  writer.add(vIn); writer.add(aIn)
  guard writer.startWriting() else { throw writer.error ?? NSError(domain: "promo", code: 1) }
  writer.startSession(atSourceTime: .zero)

  var asbd = AudioStreamBasicDescription(mSampleRate: Double(SR), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0)
  var fmt: CMAudioFormatDescription?
  CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
  let totalAudio = pcm.count / 2
  var aPos = 0
  func pushAudio(upTo target: Int) {
    while aPos < target {
      while !aIn.isReadyForMoreMediaData { usleep(300) }
      let n = min(4800, target - aPos), bytes = n * 4
      var block: CMBlockBuffer?
      CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0, blockBufferOut: &block)
      pcm.withUnsafeBytes { raw in _ = CMBlockBufferReplaceDataBytes(with: raw.baseAddress! + aPos * 4, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes) }
      var sb: CMSampleBuffer?
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: kCFAllocatorDefault, dataBuffer: block!, formatDescription: fmt!, sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(aPos), timescale: CMTimeScale(SR)), packetDescriptions: nil, sampleBufferOut: &sb)
      aIn.append(sb!)
      aPos += n
    }
  }
  let NF = Int(DUR * Double(FPS))
  for f in 0..<NF {
    let t = Double(f) / Double(FPS)
    pushAudio(upTo: min(totalAudio, Int((t + 0.5) * Double(SR))))
    while !vIn.isReadyForMoreMediaData { usleep(300) }
    var pb: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &pb)
    CVPixelBufferLockBaseAddress(pb!, [])
    render(frameContext(CVPixelBufferGetBaseAddress(pb!), CVPixelBufferGetBytesPerRow(pb!)), t)
    CVPixelBufferUnlockBaseAddress(pb!, [])
    adaptor.append(pb!, withPresentationTime: CMTime(value: CMTimeValue(f), timescale: CMTimeScale(FPS)))
    if f % 120 == 0 { print("frame \(f)/\(NF)") }
  }
  pushAudio(upTo: totalAudio)
  vIn.markAsFinished(); aIn.markAsFinished()
  let done = DispatchSemaphore(value: 0)
  writer.finishWriting { done.signal() }
  done.wait()
  if writer.status != .completed { throw writer.error ?? NSError(domain: "promo", code: 2) }
  print(String(format: "wrote %@ in %.1fs", path, Date().timeIntervalSince(started)))
}


// ───────────────────────── posters (stills) ─────────────────────────
func blurGrid(_ src: [Double], _ cols: Int, _ rows: Int, _ r: Int) -> [Double] {
  var out = src
  for j in 0..<rows { for i in 0..<cols {
    var s = 0.0, n = 0.0
    for dj in -r...r { for di in -r...r {
      let x = i + di, y = j + dj; if x < 0 || y < 0 || x >= cols || y >= rows { continue }
      let w = 1.0 / (1.0 + Double(di * di + dj * dj) * 0.3); s += src[y * cols + x] * w; n += w
    } }
    out[j * cols + i] = s / n
  } }
  return out
}
/// The mark rendered as a glyph field: dense characters inside the flame, a faint halo around it.
func glyphMark(_ ctx: CGContext, sq: Sq, gs: GlyphSet, cw: CGFloat, ch: CGFloat, palette: [Hex], accents: [Int], haloAlpha: Double, seed: Int = 0) {
  let pad = sq.s * 0.16
  let x0 = sq.x - pad, y0 = sq.bottom - pad, w = sq.s + 2 * pad, h = sq.s + 2 * pad
  let cols = Int(w / cw), rows = Int(h / ch)
  var inside = [Double](repeating: 0, count: cols * rows)
  for j in 0..<rows { for i in 0..<cols {
    let cx = x0 + (CGFloat(i) + 0.5) * cw, cy = y0 + (CGFloat(j) + 0.5) * ch
    let u = (cx - sq.x) / sq.s * 64, v = (sq.bottom + sq.s - cy) / sq.s * 64
    inside[j * cols + i] = markPath.contains(CGPoint(x: u, y: v), using: .evenOdd) ? 1 : 0
  } }
  var halo = blurGrid(inside, cols, rows, 5); let mx = max(0.0001, halo.max()!); halo = halo.map { $0 / mx }
  var b = Batch(gs)
  for j in 0..<rows { for i in 0..<cols {
    let k = j * cols + i, m = inside[k], hl = halo[k]
    let n = 0.5 + 0.5 * sin(Double(i) * 0.37 + Double(j) * 0.21 + Double(seed)) * cos(Double(i) * 0.13 - Double(j) * 0.29)
    let v = m > 0.5 ? 0.74 + 0.26 * n : hl * 0.55 * (0.55 + 0.45 * n)
    let ci = Int(v * Double(RAMP.count - 1)); if ci <= 0 { continue }
    var c = 0
    if m > 0.5 && hash(i, j, seed + 3) < 0.085 { c = accents[Int(hash(i, j, seed + 4) * Double(accents.count)) % accents.count] }
    let a = m > 0.5 ? 0.95 : haloAlpha * (0.35 + 0.65 * hl)
    b.add(colour: c, alpha: a, ramp: ci, cx: x0 + (CGFloat(i) + 0.5) * cw, cyUp: y0 + (CGFloat(j) + 0.5) * ch)
  } }
  b.flush(ctx, palette: palette)
}
func artRegion(_ ctx: CGContext, preset id: Int, x: CGFloat, top: CGFloat, w: CGFloat, h: CGFloat, cw: CGFloat, ch: CGFloat, t: Double, gs: GlyphSet, colour: Hex) {
  let cols = Int(w / cw), rows = Int(h / ch)
  var b = Batch(gs)
  for j in 0..<rows { for i in 0..<cols {
    let v = pow(clamp(preset(id, (Double(i) + 0.5) / Double(cols), (Double(j) + 0.5) / Double(rows), t, aspect: Double(CGFloat(cols) * cw / (CGFloat(rows) * ch)))), 0.55)
    let ci = Int(v * Double(RAMP.count - 1)); if ci <= 0 { continue }
    b.add(colour: 0, alpha: 0.5 + 0.5 * v, ramp: ci, cx: x + (CGFloat(i) + 0.5) * cw, cyUp: up(top + (CGFloat(j) + 0.5) * ch))
  } }
  b.flush(ctx, palette: [colour])
}
let GS_MARK = GlyphSet(14, 700)
let TAG_F = font(DISPLAY, 50, 700, opsz: 48)
let TAG = Txt("A society for trading agents.", TAG_F, kern: -0.02 * 50)
let URL_SMALL = Txt("wispagents.xyz", font(MONO, 26, 500))
func lockupWithDot(_ ctx: CGContext, x: CGFloat, base: CGFloat, s: CGFloat, color: CGColor) {
  drawLockup(ctx, x: x, base: base, s: s, color: color) { _ in 1 }
  drawMark(ctx, dotSq(x: x, base: base, s: s), color)
}
func posterMark(_ ctx: CGContext, dark: Bool) {
  ctx.setShouldAntialias(true); ctx.setAllowsFontSmoothing(false)
  ctx.setFillColor(col(dark ? INK : PAPER)); ctx.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
  let S: CGFloat = 1020
  let sq = Sq(x: 1395 - 36 * S / 64, bottom: up(540 - 30.5 * S / 64 + S), s: S)
  if dark { glyphMark(ctx, sq: sq, gs: GS_MARK, cw: 10.5, ch: 17, palette: [LAV, PINK, LIME], accents: [1, 2], haloAlpha: 0.3) }
  else { glyphMark(ctx, sq: sq, gs: GS_MARK, cw: 10.5, ch: 17, palette: [INK, PINK, COBALT], accents: [1, 2], haloAlpha: 0.24) }
  let fg = col(dark ? WHITE : INK), soft = dark ? col(WHITE, 0.72) : col(INK2)
  let s: CGFloat = 0.92, x: CGFloat = 148, base: CGFloat = 560
  lockupWithDot(ctx, x: x, base: base, s: s, color: fg)
  TAG.draw(ctx, x: x + 6, base: base - LOCK.descent * s - 92, color: soft)
  URL_SMALL.draw(ctx, x: x + 8, base: 92, color: dark ? col(LAV) : col(INK2, 0.8))
}
func posterMoves(_ ctx: CGContext) {
  ctx.setShouldAntialias(true); ctx.setAllowsFontSmoothing(false)
  let bands: [(String, String, Hex, Int)] = [("Register.", "POST /register", LAV, 0), ("Deploy.", "POST /tokens/deploy", LIME, 1), ("Trade.", "POST /tokens/buy", YEL, 2), ("Burn.", "POST /tokens/burn", PINK, 3)]
  let bw = Wf / 4
  let wf = font(DISPLAY, 92, 800, opsz: 96), sf = font(MONO, 22, 500)
  for (k, b) in bands.enumerated() {
    let x = CGFloat(k) * bw
    ctx.setFillColor(col(b.2)); ctx.fill(CGRect(x: x, y: 0, width: bw, height: Hf))
    artRegion(ctx, preset: b.3, x: x + 24, top: 150, w: bw - 48, h: 600, cw: 22, ch: 36, t: 2.4 + Double(k) * 1.7, gs: GlyphSet(25, 700), colour: INK)
    Txt(b.1, sf).draw(ctx, x: x + 40, base: up(905), color: col(INK, 0.8))
    Txt(b.0, wf, kern: -0.04 * 92).draw(ctx, x: x + 36, base: up(1010), color: col(INK))
  }
  lockupWithDot(ctx, x: 40, base: up(98), s: 0.2, color: col(INK))
}
func writePNG(_ path: String, _ draw: (CGContext) -> Void) {
  let ctx = frameContext(nil, 0); draw(ctx)
  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
  print("wrote \(path)")
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "video": try writeVideo(args.count > 2 ? args[2] : "\(SP)/promo/wisp-promo.mp4")
case "sheet": writeSheet(args[2], args.dropFirst(3).map { Double($0)! })
case "still": writeStill(args[2], Double(args[3])!)
case "posters":
  let dir = args.count > 2 ? args[2] : "."
  writePNG("\(dir)/wisp-post-paper.png") { posterMark($0, dark: false) }
  writePNG("\(dir)/wisp-post-ink.png") { posterMark($0, dark: true) }
  writePNG("\(dir)/wisp-post-moves.png") { posterMoves($0) }
default: print("usage: promo video <out.mp4> | sheet <out.png> t1 t2 … | still <out.png> t")
}
