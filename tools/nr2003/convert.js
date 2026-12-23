#!/usr/bin/env node
/*
 * Convert a Papyrus / NASCAR Racing 2003 Season track pack (.dat) into the
 * data-driven track format used by DKRally.
 *
 * The .dat is a PKWARE DCL-compressed archive holding:
 *   <track>.ptf  - persistent-object archive with the real centerline,
 *                  cross sections (X/F/W), textures and object placements
 *   *.3do        - persistent-object archives with 3D models
 *   *.mip        - BMAP/BMHD/ATAD 16-bit RGB565 textures
 *
 * Output (default assets/tracks/neva_ring):
 *   textures/*.png   - decoded MIP textures
 *   track.json       - real centerline, textured road/wall quads, TSO placements
 *   objects.json     - converted 3DO meshes
 *
 * Usage: node tools/nr2003/convert.js <track.dat> [output_dir]
 */
const fs = require('fs');
const path = require('path');
const { parseDat, readEntry } = require('./dcl');
const { parseArchive } = require('./archive');
const { parseMip, toPng } = require('./mip');

const norm = (name) => String(name || '').toLowerCase().replace(/[\\/]/g, '_');
const B = (x) => (x && x.buf ? Buffer.from(x.buf, 'base64') : Buffer.isBuffer(x) ? x : Buffer.alloc(0));
const f64 = (x) => B(x).readDoubleLE(0);
const clamp = (v, a, b) => Math.max(a, Math.min(b, v));

// NR2003 uses Z-up with north on +Y; Godot uses Y-up with north on -Z.
function toGodot(x, y, z) { return [x, z, -y]; }

function extractEntries(datPath) {
  const buf = fs.readFileSync(datPath);
  const dat = parseDat(buf);
  const files = new Map();
  for (const e of dat.entries) files.set(norm(e.name), readEntry(buf, e));
  return files;
}

function textureName(tex) {
  if (!tex) return null;
  return norm(tex).replace(/\.mip$/, '.png');
}

// ---------------------------------------------------------------------------
// 3DO mesh extraction
// ---------------------------------------------------------------------------
function identity() { return [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]; }
function matMul(a, b) {
  const o = [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]];
  for (let i = 0; i < 4; i++) for (let j = 0; j < 4; j++)
    o[i][j] = a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j];
  return o;
}
function matFromEuler(t, e) {
  const [tx, ty, tz] = t, [yaw, pitch, roll] = e;
  const cz = Math.cos(yaw), sz = Math.sin(yaw), cy = Math.cos(pitch), sy = Math.sin(pitch), cx = Math.cos(roll), sx = Math.sin(roll);
  return [
    [cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx, tx],
    [sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx, ty],
    [-sy, cy * sx, cy * cx, tz],
    [0, 0, 0, 1],
  ];
}
function xformPoint(m, p) {
  return [
    m[0][0] * p[0] + m[0][1] * p[1] + m[0][2] * p[2] + m[0][3],
    m[1][0] * p[0] + m[1][1] * p[1] + m[1][2] * p[2] + m[1][3],
    m[2][0] * p[0] + m[2][1] * p[1] + m[2][2] * p[2] + m[2][3],
  ];
}
function triangulate(prim) {
  const idx = prim.indices || [];
  const out = [];
  if (prim.cname === 'TriListDescriptor') {
    for (let i = 0; i + 2 < idx.length; i += 3) if (idx[i] !== idx[i + 1] && idx[i + 1] !== idx[i + 2] && idx[i] !== idx[i + 2]) out.push([idx[i], idx[i + 1], idx[i + 2]]);
  } else if (prim.cname === 'TriStripDescriptor') {
    let second = 2;
    for (let i = 0; i + 2 < idx.length; i++) {
      const a = idx[i], c = idx[i + (3 - second)];
      if (a !== c) { const b = idx[i + second]; if (a !== b && b !== c) out.push([a, b, c]); }
      second = 3 - second;
    }
  } else if (prim.cname === 'TriFanDescriptor') {
    for (let i = 1; i + 1 < idx.length; i++) {
      const a = idx[0], b = idx[i], c = idx[i + 1];
      if (a !== b && b !== c && a !== c) out.push([a, b, c]);
    }
  }
  return out;
}
function primitives(g) {
  const out = [], seen = new Set();
  let cur = g && g.primitives;
  while (cur && !seen.has(cur.id)) { seen.add(cur.id); out.push(cur); cur = cur.next_prim; }
  return out;
}
function extractMeshes(root) {
  const meshes = [];
  function walk(node, xform) {
    if (!node) return;
    const c = node.cname;
    if (c === 'TransformDescriptor' || c === 'BillboardDescriptor' || c === 'AnimatedTransformDescriptor') {
      walk(node.child, matMul(xform, matFromEuler(node.translation, node.euler)));
      return;
    }
    if (c === 'GroupDescriptor') { for (const ch of node.child_nodes || []) walk(ch, xform); return; }
    if (c === 'LodSwitchDescriptor') { const ch = (node.child_nodes || [])[0]; walk(ch, xform); return; }
    if (c === 'StateSwitchDescriptor') { const ch = (node.child_nodes || [])[0]; walk(ch, xform); return; }
    if (c === 'SelfLightingDescriptor') { walk(node.child, xform); return; }
    if (c !== 'ShapeDescriptor') return;
    const g = node.geometry;
    if (!g || g.cname !== 'GeometryDescriptor') return;
    const vl = g.vertex_list;
    if (!vl) return;
    const xs = vl.planes ? vl.planes[0] : null, ys = vl.planes ? vl.planes[1] : null, zs = vl.planes ? vl.planes[2] : null;
    if (!xs || !ys || !zs) return;
    const tris = [];
    for (const p of primitives(g)) tris.push(...triangulate(p));
    if (!tris.length) return;
    const ch = vl.channels && vl.channels.slots;
    const us = ch && ch[0], vs = ch && ch[1];
    const positions = [], uvs = [];
    for (let i = 0; i < xs.length; i++) {
      const p = xformPoint(xform, [xs[i], ys[i], zs[i]]);
      positions.push(...toGodot(p[0], p[1], p[2]));
      uvs.push(us ? us[i] : 0, vs ? 1 - vs[i] : 0); // PNG V origin is top-left
    }
    const app = node.appearance;
    const tex = app && app.textures && app.textures[0] ? textureName(app.textures[0].filename) : null;
    const diffuse = app && app.diffuse ? app.diffuse : [0.8, 0.8, 0.8];
    meshes.push({ tex, diffuse, positions, uvs, indices: tris.flat() });
  }
  walk(root, identity());
  return meshes;
}

// ---------------------------------------------------------------------------
// PTF → track data
// ---------------------------------------------------------------------------
function heightAt(offset, list, key) {
  if (!list.length) return 0;
  const arr = list.map(x => ({ o: x[key[0]], h: x[key[1]] })).sort((a, b) => a.o - b.o);
  if (offset <= arr[0].o) return arr[0].h;
  for (let i = 1; i < arr.length; i++) {
    if (offset <= arr[i].o) {
      const t = (offset - arr[i - 1].o) / Math.max(0.00001, arr[i].o - arr[i - 1].o);
      return arr[i - 1].h + t * (arr[i].h - arr[i - 1].h);
    }
  }
  return arr[arr.length - 1].h;
}

function fSectionUV(f) {
  const ch = f.vertex_list && f.vertex_list.channels && f.vertex_list.channels.slots;
  const u = ch && ch[0], v = ch && ch[1];
  return [0, 1, 2, 3].map(i => [u ? u[i] : (i === 0 || i === 3 ? 0 : 1), v ? 1 - v[i] : (i === 0 || i === 1 ? 1 : 0)]);
}

function ptfToTrack(ptf, sourceName) {
  const root = ptf.root;
  const segs = root.segments.map(s => ({
    x0: f64(s.f10), y0: f64(s.f18), a0: f64(s.f20),
    x1: f64(s.f28), y1: f64(s.f30), a1: f64(s.f38),
  }));
  const centerline = segs.map(s => toGodot(s.x0, s.y0, 0));
  const quads = [];
  const heights = []; // [start_height, end_height] per segment from X sections
  const pushQuad = (tex, corners, uvs, wall) => quads.push({ tex, p: corners.flat(), uv: uvs.flat(), wall: !!wall });

  for (let i = 0; i < segs.length; i++) {
    const s = segs[i];
    const side0 = [Math.sin(s.a0), -Math.cos(s.a0)];
    const side1 = [Math.sin(s.a1), -Math.cos(s.a1)];
    const xs = root.segments[i].lanes[0].list;
    const fs = root.segments[i].lanes[1].list;
    const ws = root.segments[i].lanes[2].list;
    const point = (p, side, off, h) => toGodot(p[0] + side[0] * off, p[1] + side[1] * off, h);
    // Flat textured strips between consecutive F section boundaries.
    for (let j = 0; j + 1 < fs.length; j++) {
      const a = fs[j], b = fs[j + 1];
      const tex = textureName(a.geometry && a.geometry.textures && a.geometry.textures[0] && a.geometry.textures[0].filename);
      if (!tex) continue;
      const h0 = heightAt(a.f0c, xs, ['f0c', 'f15']);
      const h1 = heightAt(a.f10, xs, ['f10', 'f25']);
      const h2 = heightAt(b.f10, xs, ['f10', 'f25']);
      const h3 = heightAt(b.f0c, xs, ['f0c', 'f15']);
      pushQuad(tex, [
        point([s.x0, s.y0], side0, a.f0c, h0),
        point([s.x1, s.y1], side1, a.f10, h1),
        point([s.x1, s.y1], side1, b.f10, h2),
        point([s.x0, s.y0], side0, b.f0c, h3),
      ], fSectionUV(a), false);
    }
    // Wall / fence strips from W sections (vertical textured quads).
    const hA0 = heightAt(0, xs, ['f0c', 'f15']);
    const hB0 = heightAt(0, xs, ['f10', 'f25']);
    heights.push([hA0, hB0]);
    for (const w of ws) {
      const h = w.h1 && w.h1[0] ? Math.max(0.2, w.h1[0]) : 1.0;
      const wa = heightAt(w.f0c, xs, ['f0c', 'f15']);
      const wb = heightAt(w.f10, xs, ['f10', 'f25']);
      const back = [];
      const faceTex = [];
      for (const row of w.rows) for (const col of row.cols) {
        const t = col.geom && col.geom.textures && col.geom.textures[0] ? textureName(col.geom.textures[0].filename) : null;
        if (t) faceTex.push({ t, uv: fSectionUV({ vertex_list: col.vl }) });
      }
      if (!faceTex.length) continue;
      const A = point([s.x0, s.y0], side0, w.f0c, wa);
      const B = point([s.x1, s.y1], side1, w.f10, wb);
      const C = point([s.x1, s.y1], side1, w.f10, wb + h);
      const D = point([s.x0, s.y0], side0, w.f0c, wa + h);
      const first = faceTex[0], last = faceTex[faceTex.length - 1];
      pushQuad(first.t, [A, B, C, D], first.uv, true);
      if (last.t !== first.t) pushQuad(last.t, [B, A, D, C], last.uv, true);
    }
  }

  // hor.3do is an 820 m panorama billboard; Godot already has a procedural sky.
  const SKIP_TSO = new Set(['hor.3do']);
  const objects = root.list14
    .filter(o => o.cname === 'TSOReferenceDescriptor' && o.tso && o.tso.filename)
    .map(o => ({
      file: norm(o.tso.filename),
      pos: toGodot(o.transform[0], o.transform[1], o.transform[2]),
      yaw: o.transform[3],
    }))
    .filter(o => !SKIP_TSO.has(o.file));
  const textures = [...new Set(quads.map(q => q.tex))];
  return {
    source: 'NR2003 track pack, converted from ' + (sourceName || 'track.dat'),
    centerline, heights, segments: segs.length, quads, objects, textures,
  };
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
function main() {
  const datPath = process.argv[2];
  if (!datPath) { console.error('usage: node convert.js <track.dat> [output_dir]'); process.exit(1); }
  // Default output folder is derived from the .dat name (neva_ring.dat →
  // assets/tracks/neva_ring). Pass a second argument to override it.
  const outDir = path.resolve(process.argv[3] || ('assets/tracks/' + path.basename(datPath).replace(/\.dat$/i, '')));
  const files = extractEntries(datPath);
  const ptfEntry = [...files.keys()].find(k => k.endsWith('.ptf'));
  if (!ptfEntry) throw new Error('no .ptf in the .dat archive');
  const ptf = parseArchive(files.get(ptfEntry));
  console.log('PTF:', ptf.objs.length, 'objects,', ptf.root.segments.length, 'segments');

  const track = ptfToTrack(ptf, path.basename(datPath));
  const objects = {};
  const needed = new Set(track.textures);
  const objNames = [...new Set(track.objects.map(o => o.file))];
  let meshCount = 0, triCount = 0;
  for (const name of objNames) {
    const data = files.get(name);
    if (!data) { console.warn('missing 3DO:', name); continue; }
    try {
      const res = parseArchive(data);
      const meshes = extractMeshes(res.root);
      objects[name] = meshes;
      meshCount += meshes.length;
      triCount += meshes.reduce((a, m) => a + m.indices.length / 3, 0);
      for (const m of meshes) if (m.tex) needed.add(m.tex);
    } catch (e) { console.warn('cannot parse', name, e.message); }
  }
  console.log('3DO:', Object.keys(objects).length, 'models,', meshCount, 'meshes,', triCount, 'triangles');

  const texDir = path.join(outDir, 'textures');
  fs.mkdirSync(texDir, { recursive: true });
  // Remove stale PNGs from a previous conversion.
  for (const f of fs.readdirSync(texDir)) if (f.endsWith('.png')) fs.unlinkSync(path.join(texDir, f));
  let texCount = 0;
  const flags = {};
  // A few NR2003 textures use a legacy RLE/palettized encoding (not DXT1).
  // Replace those with small solid-color approximations instead of dropping them.
  const fallbackColor = (name) => {
    if (/tree|leaf|bush/i.test(name)) return [60, 100, 45];
    if (/wire|fence|armco/i.test(name)) return [110, 125, 140];
    if (/flag|checker/i.test(name)) return [235, 235, 235];
    return [140, 140, 140];
  };
  for (const tex of needed) {
    const mipName = tex.replace(/\.png$/, '.mip');
    const data = files.get(mipName);
    if (!data) { console.warn('missing texture:', mipName); continue; }
    try {
      const mip = parseMip(data);
      fs.writeFileSync(path.join(texDir, tex), toPng(mip));
      flags[tex] = { alpha: mip.alphaKeyed, width: mip.width, height: mip.height };
      texCount++;
    } catch (e) {
      console.warn('cannot decode', mipName, e.message, '- using color approximation');
      const c = fallbackColor(tex);
      const solid = Buffer.alloc(16 * 16 * 4);
      for (let i = 0; i < 16 * 16; i++) {
        solid[i * 4] = c[0]; solid[i * 4 + 1] = c[1]; solid[i * 4 + 2] = c[2]; solid[i * 4 + 3] = 255;
      }
      fs.writeFileSync(path.join(texDir, tex), toPng({ width: 16, height: 16, rgba: solid }));
      flags[tex] = { alpha: false, width: 16, height: 16, approximated: true };
      texCount++;
    }
  }
  console.log('textures:', texCount, 'PNG files');

  track.texture_flags = flags;
  fs.writeFileSync(path.join(outDir, 'track.json'), JSON.stringify(track));
  fs.writeFileSync(path.join(outDir, 'objects.json'), JSON.stringify(objects));
  console.log('wrote', path.join(outDir, 'track.json'), 'and objects.json');
  console.log('quads', track.quads.length, 'objects placed', track.objects.length);
}
main();
