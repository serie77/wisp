"use client";
import { useEffect, useRef } from "react";
import { MARK_PATH } from "./Logo";

/**
 * Animated version of brand/galaxy.html: the wisp mark in glyph tiles, standing in a tilted disc of four
 * coloured spiral arms, with small wisps in orbit. Geometry is worked out once per size; each frame only
 * rotates the disc, so it stays cheap enough for a 2D canvas.
 */
const INK = "#0b0b0c";
const ARMS = ["#b9b3ff", "#b4ff3c", "#f5f06a", "#ff5fb4"];
const RAMP = " .·:-=+*#%@";
const TAU = Math.PI * 2;
const ROLL = -0.235, TILT = 0.4, PERSP = 0.42;
const WISPS = [
  { r: 1.2, th: 2.5, s: 0.1, c: "#ffffff" }, { r: 1.62, th: 0.6, s: 0.1, c: "#ffffff" }, { r: 1.98, th: 6.1, s: 0.085, c: "#ff5fb4" },
  { r: 2.05, th: 3.1, s: 0.085, c: "#f5f06a" }, { r: 1.72, th: 4.1, s: 0.07, c: "#b4ff3c" }, { r: 1.5, th: 1.5, s: 0.11, c: "#b9b3ff" },
];
const smooth = (a: number, b: number, x: number) => { const t = Math.min(1, Math.max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t); };
const mod = (x: number, n: number) => ((x % n) + n) % n;
const hash = (i: number, j: number) => { let h = (Math.imul(i, 374761393) + Math.imul(j, 668265263)) | 0; h = Math.imul(h ^ (h >>> 13), 1274126177); return ((h ^ (h >>> 16)) >>> 0) / 4294967296; };

type Cell = { x: number; y: number; r: number; th: number; lr: number; env: number; h: number; kind: 0 | 1 | 2 }; // 0 space, 1 flame, 2 gap around it

export function Galaxy({ className = "" }: { className?: string }) {
  const ref = useRef<HTMLCanvasElement>(null);
  useEffect(() => {
    const c = ref.current; if (!c) return;
    const ctx = c.getContext("2d")!, mark = new Path2D(MARK_PATH);
    const cr = Math.cos(ROLL), sr = Math.sin(ROLL);
    let W = 0, H = 0, dpr = 1, CW = 9, CH = 15, cx = 0, cy = 0, unit = 1, size = 1, cells: Cell[] = [];

    const layout = () => {
      const w = c.clientWidth, h = c.clientHeight, d = Math.min(devicePixelRatio || 1, 2);
      if (w === W && h === H && d === dpr) return;
      W = w; H = h; dpr = d; c.width = Math.floor(w * d); c.height = Math.floor(h * d);
      const narrow = w < 760, span = narrow ? Math.min(h * 0.58, w * 0.95) : h;   // on phones the art sits above the text
      CW = narrow ? 6 : 9; CH = narrow ? 10 : 15;
      cx = narrow ? w * 0.52 : w * 0.7; cy = span * 0.66; unit = span * 0.384; size = span * 0.88;
      const cols = Math.ceil(w / CW), rows = Math.ceil(h / CH), inside = new Uint8Array(cols * rows);
      const fx = cx - (36 * size) / 64, fy = cy + span * 0.14 - (58 * size) / 64;
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      for (let j = 0; j < rows; j++) for (let i = 0; i < cols; i++) {
        let n = 0;
        for (let b = 0; b < 3; b++) for (let a = 0; a < 3; a++) if (ctx.isPointInPath(mark, (((i + (a + 0.5) / 3) * CW - fx) / size) * 64, (((j + (b + 0.5) / 3) * CH - fy) / size) * 64, "evenodd")) n++;
        inside[j * cols + i] = n >= 2 ? 1 : 0;
      }
      cells = [];
      for (let j = 0; j < rows; j++) for (let i = 0; i < cols; i++) {
        let kind: Cell["kind"] = inside[j * cols + i] ? 1 : 0;
        for (let b = -1; b <= 1 && !kind; b++) for (let a = -2; a <= 2; a++) if (inside[(j + b) * cols + i + a]) { kind = 2; break; }
        const dx = ((i + 0.5) * CW - cx) / unit, dy = ((j + 0.5) * CH - cy) / unit, p = dx * cr + dy * sr, q = -dx * sr + dy * cr, k = Math.max(0.3, 1 + PERSP * q);
        const u = p / k, v = q / TILT / k, r = Math.hypot(u, v);
        cells.push({ x: i * CW, y: j * CH, r, th: Math.atan2(v, u), lr: Math.log(r + 0.12), env: smooth(0.42, 0.72, r) * (1 - smooth(1.9, 3.3, r)), h: hash(i, j), kind });
      }
    };
    const put = (cell: Cell, v: number, color: string, solid: boolean) => {
      const g = RAMP[Math.floor(Math.min(0.999, v) * RAMP.length)]; if (g === " ") return;
      ctx.fillStyle = color;
      if (solid) { ctx.globalAlpha = 1; ctx.fillRect(cell.x, cell.y, CW + 0.5, CH + 0.5); ctx.fillStyle = INK; ctx.globalAlpha = 0.75; }
      else ctx.globalAlpha = Math.min(1, 0.35 + v * 0.8);
      ctx.fillText(g, cell.x + CW / 2, cell.y + CH / 2 + 0.5);
    };
    const drawWisp = (w: (typeof WISPS)[number], th: number) => {
      const u = w.r * Math.cos(th), v = w.r * Math.sin(th), q = (v * TILT) / (1 - PERSP * v * TILT), k = 1 + PERSP * q, p = u * k, s = Math.max(22, w.s * size * k);
      ctx.save(); ctx.globalAlpha = 1;
      ctx.translate(cx + (p * cr - q * sr) * unit - (36 * s) / 64, cy + (p * sr + q * cr) * unit - (40 * s) / 64); ctx.scale(s / 64, s / 64);
      ctx.strokeStyle = INK; ctx.lineWidth = 7; ctx.lineJoin = "round"; ctx.stroke(mark); ctx.fillStyle = w.c; ctx.fill(mark, "evenodd"); ctx.restore();
    };

    let mx = -1e4, my = -1e4;
    const host = c.parentElement ?? c;
    const onMove = (e: PointerEvent) => { const r = c.getBoundingClientRect(); mx = e.clientX - r.left; my = e.clientY - r.top; };
    const onLeave = () => { mx = -1e4; };
    host.addEventListener("pointermove", onMove, { passive: true }); host.addEventListener("pointerleave", onLeave);
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let visible = false; const io = new IntersectionObserver((es) => (visible = es[0]?.isIntersecting ?? true)); io.observe(c);
    const start = performance.now(); let raf = 0, last = 0;
    const draw = (now: number) => {
      raf = requestAnimationFrame(draw);
      if (!visible || now - last < 1000 / 24) return; last = now;
      if (!c.clientWidth || !c.clientHeight) return;
      layout();
      const t = reduced ? 0 : (now - start) / 1000, spin = t * 0.07;
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0); ctx.globalAlpha = 1; ctx.fillStyle = INK; ctx.fillRect(0, 0, W, H);
      ctx.font = `700 ${CH * 0.86}px ui-monospace, Menlo, Consolas, monospace`; ctx.textAlign = "center"; ctx.textBaseline = "middle";
      const angles = WISPS.map((w) => mod(w.th + t * 0.16, TAU));
      for (const cell of cells) {
        if (cell.kind) continue;
        const th = cell.th - spin, warp = 0.2 * Math.sin(2 * th + 3 * cell.lr) + 0.1 * Math.sin(5 * th - 4 * cell.lr);
        const s = mod(((th + 2.35 * cell.lr + warp) / TAU) * 4, 4), arm = Math.floor(s), f = s - arm;
        const streak = 0.5 + 0.28 * Math.sin(f * 20 + arm * 7 + 3 * cell.lr) + 0.22 * Math.sin(7 * th - 9 * cell.lr + f * 5);
        const near = Math.max(0, 1 - Math.hypot(cell.x - mx, cell.y - my) / 130);
        let v = Math.pow(Math.sin(Math.PI * f), 0.75) * (0.3 + 0.95 * streak) * cell.env + near * 0.35, color = ARMS[arm], solid = v > 0.56 + (cell.h - 0.5) * 0.18;
        for (let k = 0; k < WISPS.length; k++) {
          const w = WISPS[k], off = Math.abs(cell.r - w.r); if (off > 0.06) continue;
          const back = mod(angles[k] - cell.th, TAU); if (back > 0.9) continue;
          const tail = 1 - back / 0.9; if (off > 0.05 * tail + 0.01) continue;
          v = 0.5 + 0.45 * tail; color = w.c; solid = tail > 0.35;
        }
        if (v > 0.1) put(cell, v, color, solid);
        else if (cell.h < 0.006) put(cell, 0.3 + 0.5 * Math.abs(Math.sin(t * 0.8 + cell.h * 4000)), ARMS[Math.floor(cell.h * 1e5) % 4], false);
      }
      WISPS.forEach((w, k) => { if (Math.sin(angles[k]) < 0) drawWisp(w, angles[k]); });   // far side: behind the flame
      ctx.fillStyle = INK; ctx.globalAlpha = 1;
      for (const cell of cells) if (cell.kind) ctx.fillRect(cell.x, cell.y, CW + 0.5, CH + 0.5);
      for (const cell of cells) if (cell.kind === 1) {
        const lick = 0.5 + 0.5 * Math.sin(cell.x * 0.03 + cell.y * 0.021 + t * 1.6 + 1.3 * Math.sin(cell.y * 0.03 - t));
        const low = (cell.y - cy) / unit + 0.35 * lick + (cell.h - 0.5) * 0.12;
        put(cell, 0.4 + 0.5 * lick, cell.h > 0.965 ? ARMS[Math.floor(cell.h * 1e4) % 4] : low > 0.42 ? "#b9b3ff" : low > 0.2 ? "#dedbff" : "#ffffff", true);
      }
      WISPS.forEach((w, k) => { if (Math.sin(angles[k]) >= 0) drawWisp(w, angles[k]); });
    };
    raf = requestAnimationFrame(draw);
    return () => { cancelAnimationFrame(raf); io.disconnect(); host.removeEventListener("pointermove", onMove); host.removeEventListener("pointerleave", onLeave); };
  }, []);
  return <canvas ref={ref} className={`h-full w-full ${className}`} aria-hidden="true" />;
}
