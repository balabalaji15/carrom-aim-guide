#!/usr/bin/env node
// Renders the 1024x1024 opaque app icon with signed-distance shapes and writes it as a PNG.
// No dependencies: uses Node's built-in zlib for PNG compression.
// Usage: node Tools/generate-icon.mjs

import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT = path.join(ROOT, 'CarromAimGuide', 'Resources', 'Assets.xcassets', 'AppIcon.appiconset', 'AppIcon.png');

const W = 1024;
const H = 1024;
const buf = new Float32Array(W * H * 3);

const clamp = (v, lo, hi) => Math.min(hi, Math.max(lo, v));
const mix = (a, b, t) => a + (b - a) * t;
const smooth = (edge0, edge1, x) => {
  const t = clamp((x - edge0) / (edge1 - edge0), 0, 1);
  return t * t * (3 - 2 * t);
};
const hex = (value) => [((value >> 16) & 255) / 255, ((value >> 8) & 255) / 255, (value & 255) / 255];

// Layers are composited back-to-front with "over" blending using coverage as alpha.
function blend(i, rgb, alpha) {
  if (alpha <= 0) return;
  const a = clamp(alpha, 0, 1);
  buf[i * 3] = mix(buf[i * 3], rgb[0], a);
  buf[i * 3 + 1] = mix(buf[i * 3 + 1], rgb[1], a);
  buf[i * 3 + 2] = mix(buf[i * 3 + 2], rgb[2], a);
}

// ---------------------------------------------------------------------------------------------
// Signed-distance helpers
// ---------------------------------------------------------------------------------------------
const sdCircle = (x, y, cx, cy, r) => Math.hypot(x - cx, y - cy) - r;

function sdRoundedBox(x, y, cx, cy, halfW, halfH, radius) {
  const qx = Math.abs(x - cx) - (halfW - radius);
  const qy = Math.abs(y - cy) - (halfH - radius);
  return Math.hypot(Math.max(qx, 0), Math.max(qy, 0)) + Math.min(Math.max(qx, qy), 0) - radius;
}

function sdSegment(px, py, ax, ay, bx, by) {
  const pax = px - ax;
  const pay = py - ay;
  const bax = bx - ax;
  const bay = by - ay;
  const h = clamp((pax * bax + pay * bay) / (bax * bax + bay * bay), 0, 1);
  return Math.hypot(pax - bax * h, pay - bay * h);
}

// Coverage of a filled shape given signed distance (negative = inside).
const fill = (d) => clamp(0.5 - d, 0, 1);
// Coverage of a stroked shape of half-width w around the boundary of a shape.
const stroke = (d, w) => clamp(0.5 + w - Math.abs(d), 0, 1);
// Glow that falls off with distance inside/outside a shape.
const glow = (d, radius) => Math.exp(-Math.max(d, 0) / radius);

// ---------------------------------------------------------------------------------------------
// Palette
// ---------------------------------------------------------------------------------------------
const BG = hex(0x0a0c0b);
const BG_HI = hex(0x131a14);
const WOOD_DARK = hex(0x1c140c);
const WOOD_MID = hex(0x3d2918);
const WOOD_LIGHT = hex(0x5c3e22);
const LIME = hex(0xc6ff3d);
const CYAN = hex(0x5ce1e6);
const IVORY = hex(0xf3ead8);
const CREAM = hex(0xfff7e6);
const POCKET = hex(0x060606);

// Core geometry
const BOARD_C = 512;
const BOARD_HALF = 372;
const BOARD_R = 132;

const POCKET_LL = [236, 788];
const POCKET_LR = [788, 788];
const POCKET_UL = [236, 236];
const POCKET_UR = [788, 236];
const POCKET_R = 46;

const STRIKER = [762, 762];
const STRIKER_R = 80;
const GHOST = [540, 540];
const GHOST_R = 80;
const COIN = [432, 432];
const COIN_R = 64;

// ---------------------------------------------------------------------------------------------
// Render
// ---------------------------------------------------------------------------------------------
for (let y = 0; y < H; y++) {
  for (let x = 0; x < W; x++) {
    const i = y * W + x;
    const px = x + 0.5;
    const py = y + 0.5;

    // 1. Background: deep charcoal with a soft diagonal lime aura.
    const auraD = Math.hypot(px - 470, py - 500);
    const aura = Math.exp(-(auraD * auraD) / (2 * 300 * 300));
    const grad = clamp(py / H, 0, 1);
    for (let c = 0; c < 3; c++) {
      buf[i * 3 + c] = mix(mix(BG[c], BG_HI[c], grad * 0.9), LIME[c], aura * 0.10);
    }

    // 2. Board shadow + lime rim glow.
    const boardD = sdRoundedBox(px, py, BOARD_C, BOARD_C, BOARD_HALF, BOARD_HALF, BOARD_R);
    const rim = glow(+boardD, 26);
    blend(i, LIME, rim * 0.22 * smooth(-10, 0, boardD + 40));
    // Soft drop shadow.
    const shadowD = sdRoundedBox(px, py, BOARD_C, BOARD_C + 18, BOARD_HALF + 8, BOARD_HALF + 8, BOARD_R + 8);
    blend(i, [0, 0, 0], fill(shadowD) * 0.55);

    // 3. Board surface.
    const boardCoverage = fill(boardD);
    if (boardCoverage > 0) {
      // Radial-ish wood sheen with faint horizontal grain.
      const nx = (px - BOARD_C) / BOARD_HALF;
      const ny = (py - BOARD_C) / BOARD_HALF;
      const sheen = clamp(1 - Math.hypot(nx + 0.35, ny + 0.45) * 0.72, 0, 1);
      const grain = Math.sin(py * 0.085 + Math.sin(px * 0.012) * 1.5) * 0.5 + 0.5;
      const wood = [0, 1, 2].map((c) => {
        const base = mix(WOOD_DARK[c], WOOD_MID[c], clamp(sheen * 0.85 + grain * 0.12, 0, 1));
        return mix(base, WOOD_LIGHT[c], Math.pow(sheen, 2.4));
      });
      for (let c = 0; c < 3; c++) blend(i, [wood[c], wood[c], wood[c]], boardCoverage);
    }

    // Inner bevel lines.
    blend(i, hex(0x5b4225), stroke(boardD + 12, 2.2) * 0.55);
    blend(i, LIME, stroke(boardD + 2.5, 4.5) * 0.88);
    blend(i, hex(0xffffff), stroke(boardD + 1.5, 1.0) * 0.25);

    // 4. Pockets.
    for (const [cx, cy] of [POCKET_LL, POCKET_LR, POCKET_UL, POCKET_UR]) {
      const pd = sdCircle(px, py, cx, cy, POCKET_R);
      // Bright base ring inside the board.
      blend(i, hex(0x6e5227), stroke(pd, 5) * 0.9);
      blend(i, LIME, stroke(pd - 3, 1.4) * 0.35);
      // Dark hole with a slight inner gradient.
      const hole = fill(pd);
      if (hole > 0) {
        const depth = clamp(1 - Math.hypot(px - cx, py - cy) / POCKET_R, 0, 1);
        blend(i, [mix(0.06, 0.0, depth), mix(0.05, 0.0, depth), mix(0.04, 0.0, depth)], hole);
      }
    }

    // 5. Coin-to-pocket line: cyan dashes with glow.
    const seg = sdSegment(px, py, COIN[0] - 46, COIN[1] - 46, POCKET_UL[0] + 50, POCKET_UL[1] + 50);
    // Dash pattern along the segment parameter.
    const t = clamp(((px - (COIN[0] - 46)) * (POCKET_UL[0] + 50 - (COIN[0] - 46)) + (py - (COIN[1] - 46)) * (POCKET_UL[1] + 50 - (COIN[1] - 46))) / (2 * 150 * 150), 0, 1);
    const dashOn = (t * 3.2) % 1 < 0.58 ? 1 : 0;
    blend(i, CYAN, glow(seg, 12) * 0.30);
    blend(i, CYAN, fill(seg - 6.5) * dashOn * 0.95);
    blend(i, hex(0xe9ffff), fill(seg - 2.2) * dashOn * 0.85);

    // 6. Aim line from striker to ghost ball, with arrow head near the ghost ball.
    const aimSeg = sdSegment(px, py, STRIKER[0], STRIKER[1], GHOST[0], GHOST[1]);
    const uxD = (GHOST[0] - STRIKER[0]) / Math.hypot(GHOST[0] - STRIKER[0], GHOST[1] - STRIKER[1]);
    const uyD = (GHOST[1] - STRIKER[1]) / Math.hypot(GHOST[0] - STRIKER[0], GHOST[1] - STRIKER[1]);
    blend(i, LIME, glow(aimSeg, 22) * 0.36);
    blend(i, LIME, fill(aimSeg - 10) * 1.0);
    blend(i, hex(0xf4ffd0), fill(aimSeg - 3.4) * 0.92);

    // Arrow head on the aim line, a little before the ghost ball.
    const tipT = Math.hypot(GHOST[0] - STRIKER[0], GHOST[1] - STRIKER[1]) - GHOST_R - 10;
    const tip = [STRIKER[0] + uxD * tipT, STRIKER[1] + uyD * tipT];
    const base = [tip[0] - uxD * 44, tip[1] - uyD * 44];
    const perp = [-uyD, uxD];
    const halfW = 30;
    const a = [base[0] + perp[0] * halfW, base[1] + perp[1] * halfW];
    const b = [base[0] - perp[0] * halfW, base[1] - perp[1] * halfW];
    const tri = sdTriangle(px, py, tip, a, b);
    blend(i, LIME, glow(tri, 14) * 0.35);
    blend(i, LIME, fill(tri));
    blend(i, hex(0xf6ffd8), fill(tri) * 0.28);

    // 7. Ghost ball: lime dashed ring with soft fill.
    const gd = sdCircle(px, py, GHOST[0], GHOST[1], GHOST_R);
    blend(i, LIME, fill(gd) * 0.10);
    const angle = Math.atan2(py - GHOST[1], px - GHOST[0]);
    const ghostDash = ((angle / (Math.PI * 2) + 1) * 8) % 1 < 0.58 ? 1 : 0;
    blend(i, LIME, glow(gd, 9) * 0.16);
    blend(i, LIME, stroke(gd, 6.5) * ghostDash);
    blend(i, hex(0xffffff), stroke(gd + 1, 1.6) * ghostDash * 0.55);

    // 8. Target coin: ivory disc with ring and soft side shading.
    const cd = sdCircle(px, py, COIN[0], COIN[1], COIN_R);
    blend(i, [0, 0, 0], fill(sdCircle(px, py, COIN[0] + 4, COIN[1] + 8, COIN_R + 4)) * 0.35);
    const coinCov = fill(cd);
    if (coinCov > 0) {
      const lx = (px - COIN[0]) / COIN_R;
      const ly = (py - COIN[1]) / COIN_R;
      const light = clamp(0.5 - lx * 0.35 - ly * 0.42, 0, 1);
      const coinColor = [0, 1, 2].map((c) => mix(IVORY[c] * 0.66, CREAM[c], 0.35 + light * 0.7));
      for (let c = 0; c < 3; c++) buf[i * 3 + c] = mix(buf[i * 3 + c], coinColor[c], coinCov);
      blend(i, hex(0xb89b6a), stroke(sdCircle(px, py, COIN[0], COIN[1], COIN_R - 6), 2.4) * 0.85);
      blend(i, hex(0xd8c298), stroke(sdCircle(px, py, COIN[0], COIN[1], COIN_R - 20), 2.2) * 0.8);
    }
    // Warm highlight hugging the coin edge (keeps the coin readable on the dark board).
    blend(i, hex(0xfff3d6), stroke(cd + 4, 2.2) * 0.42);

    // 9. Striker: cream disc with double rim and a bright specular highlight.
    const sd = sdCircle(px, py, STRIKER[0], STRIKER[1], STRIKER_R);
    blend(i, [0, 0, 0], fill(sdCircle(px, py, STRIKER[0] + 5, STRIKER[1] + 10, STRIKER_R + 5)) * 0.45);
    const strikerCov = fill(sd);
    if (strikerCov > 0) {
      const lx = (px - STRIKER[0]) / STRIKER_R;
      const ly = (py - STRIKER[1]) / STRIKER_R;
      const light = clamp(0.62 - lx * 0.32 - ly * 0.40, 0, 1);
      const base = [0, 1, 2].map((c) => mix(CREAM[c] * 0.70, CREAM[c], light));
      for (let c = 0; c < 3; c++) buf[i * 3 + c] = mix(buf[i * 3 + c], base[c], strikerCov);
      // Inner lime ring: the striker is the "aim handle" of the icon.
      blend(i, LIME, stroke(sdCircle(px, py, STRIKER[0], STRIKER[1], STRIKER_R - 12), 4.2) * 0.92);
      blend(i, hex(0x1a1c18), stroke(sdCircle(px, py, STRIKER[0], STRIKER[1], STRIKER_R - 26), 1.6) * 0.35);
    }
    blend(i, hex(0xffffff), stroke(sd + 2.5, 2.4) * 0.75);
    blend(i, LIME, stroke(sd + 7, 1.8) * 0.42);

    // 10. Small corner glints and vignette to finish.
    const vig = clamp(1 - Math.hypot(px - 512, py - 512) / 760, 0, 1);
    blend(i, [0, 0, 0], (1 - vig) * 0.32);
  }
}

// Triangle SDF (positive inside test inverted to negative inside).
function sdTriangle(px, py, p0, p1, p2) {
  const e0 = [p1[0] - p0[0], p1[1] - p0[1]];
  const e1 = [p2[0] - p1[0], p2[1] - p1[1]];
  const e2 = [p0[0] - p2[0], p0[1] - p2[1]];
  const v0 = [px - p0[0], py - p0[1]];
  const v1 = [px - p1[0], py - p1[1]];
  const v2 = [px - p2[0], py - p2[1]];
  const t0 = clamp((v0[0] * e0[0] + v0[1] * e0[1]) / (e0[0] * e0[0] + e0[1] * e0[1]), 0, 1);
  const t1 = clamp((v1[0] * e1[0] + v1[1] * e1[1]) / (e1[0] * e1[0] + e1[1] * e1[1]), 0, 1);
  const t2 = clamp((v2[0] * e2[0] + v2[1] * e2[1]) / (e2[0] * e2[0] + e2[1] * e2[1]), 0, 1);
  const d0 = Math.hypot(v0[0] - e0[0] * t0, v0[1] - e0[1] * t0);
  const d1 = Math.hypot(v1[0] - e1[0] * t1, v1[1] - e1[1] * t1);
  const d2 = Math.hypot(v2[0] - e2[0] * t2, v2[1] - e2[1] * t2);
  const dist = Math.min(d0, d1, d2);
  // Orientation
  const sign0 = Math.sign(e0[0] * v0[1] - e0[1] * v0[0]);
  const sign1 = Math.sign(e1[0] * v1[1] - e1[1] * v1[0]);
  const sign2 = Math.sign(e2[0] * v2[1] - e2[1] * v2[0]);
  const inside = sign0 >= 0 && sign1 >= 0 && sign2 >= 0;
  return inside ? -dist : dist;
}

// ---------------------------------------------------------------------------------------------
// PNG encoding (RGB8, filter 0)
// ---------------------------------------------------------------------------------------------
const raw = Buffer.alloc((W * 3 + 1) * H);
for (let y = 0; y < H; y++) {
  const row = y * (W * 3 + 1);
  raw[row] = 0;
  for (let x = 0; x < W; x++) {
    const i = (y * W + x) * 3;
    // Tiny dither to avoid banding in the dark gradients.
    const dither = ((x * 7919 + y * 104729) % 5) / 5 - 0.4;
    for (let c = 0; c < 3; c++) {
      const value = clamp(buf[i + c] * 255 + dither, 0, 255);
      raw[row + 1 + x * 3 + c] = Math.round(value);
    }
  }
}

function crc32(buffer) {
  let crc = 0xffffffff;
  for (let i = 0; i < buffer.length; i++) {
    crc ^= buffer[i];
    for (let k = 0; k < 8; k++) {
      crc = (crc >>> 1) ^ (0xedb88320 & -(crc & 1));
    }
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function chunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, 'ascii');
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([typeBuf, data])), 0);
  return Buffer.concat([len, typeBuf, data, crc]);
}

const ihdr = Buffer.alloc(13);
ihdr.writeUInt32BE(W, 0);
ihdr.writeUInt32BE(H, 4);
ihdr[8] = 8; // bit depth
ihdr[9] = 2; // colour type: truecolour RGB
ihdr[10] = 0;
ihdr[11] = 0;
ihdr[12] = 0;

const png = Buffer.concat([
  Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
  chunk('IHDR', ihdr),
  chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
  chunk('IEND', Buffer.alloc(0))
]);

fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, png);
console.log(`Wrote ${OUT} (${png.length} bytes, ${W}x${H})`);
