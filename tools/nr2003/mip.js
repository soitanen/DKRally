// Decode Papyrus/NR2003 .mip files (BMAP/BMHD/DATA container).
// Each level is DXT1/BC1-compressed: 8 bytes per 4x4 pixel block.
// Pure Node.js, no dependencies. Used by convert.js.
const zlib = require('zlib');

function parseMip(buf) {
  if (buf.length < 44) throw new Error('mip too short');
  const head = {
    type: buf.readUInt32LE(0),
    mipCount: buf.readUInt32LE(4),
    unk8: buf.readUInt32LE(8),
    colorKey: buf.readUInt32LE(12),
    chunkCount: buf.readUInt32LE(16),
    flags: buf.readUInt32LE(20),
    detail: buf.readFloatLE(24),
  };
  const levels = [];
  let p = 32;
  while (p + 12 <= buf.length) {
    const tag = buf.slice(p, p + 4).toString('latin1');
    const zero = buf.readUInt32LE(p + 4);
    const size = buf.readUInt32LE(p + 8);
    p += 12;
    if (tag === 'PAMB') {
      let f1 = 0, f2 = 0, data = null;
      let q = p;
      const end = p + size;
      while (q + 12 <= end) {
        const t = buf.slice(q, q + 4).toString('latin1');
        const s = buf.readUInt32LE(q + 8);
        q += 12;
        if (t === 'DHMB') {
          // BMHD: [size+10, width*256, height*128, flags]
          f1 = buf.readUInt32LE(q + 4);
          f2 = buf.readUInt32LE(q + 8);
        } else if (t === 'ATAD') {
          data = buf.slice(q, q + s);
        }
        q += s + ((4 - (s % 4)) % 4);
      }
      if (f1 && f2 && data) levels.push({ f1, f2, data });
    }
    p += size;
  }
  if (!levels.length) throw new Error('no mip levels');
  // Largest DATA chunk is the base texture.
  levels.sort((a, b) => a.data.length - b.data.length);
  const base = levels[levels.length - 1];
  return { ...head, ...decodeLevel(base, head) };
}

function decodeLevel(level, head) {
  // DXT1: 8 bytes describe a 4x4 block → 2 bytes per pixel for the base level.
  if (level.data.length % 8 !== 0) throw new Error('not a DXT1 mip level (RLE/palettized)');
  const pixels = level.data.length * 2;
  if (pixels < 16) throw new Error('empty mip level');
  // BMHD stores width * 256 and height * 128. Derive the exact dimensions from
  // the aspect ratio (W/H = f1 / (2*f2)) and the pixel count.
  const ratio = level.f1 / (2 * level.f2);
  let w = Math.round(Math.sqrt(pixels * ratio));
  let h = Math.round(Math.sqrt(pixels / ratio));
  if (w < 4) w = 4;
  if (h < 4) h = 4;
  // Dimensions are powers of two; snap to the nearest ones.
  const pow2 = (n) => 1 << Math.round(Math.log2(n));
  w = pow2(w); h = pow2(h);
  while (w * h < pixels && (w <= 2048 || h <= 2048)) { if (w <= h) w *= 2; else h *= 2; }
  while (w * h > pixels && (w > 4 || h > 4)) { if (w >= h && w > 4) w /= 2; else h /= 2; }
  // Alpha-keyed textures (trees, horizon, fences) use DXT1 1-bit alpha.
  const alphaKeyed = ((head.type >>> 24) === 3) && (head.flags & 1) !== 0;
  const rgba = Buffer.alloc(w * h * 4);
  const bx = w / 4;
  const rgb565 = (v) => {
    const r = (v >> 11) << 3, g = ((v >> 5) & 63) << 2, b = (v & 31) << 3;
    return [r | (r >> 5), g | (g >> 6), b | (b >> 5)];
  };
  for (let block = 0; block < level.data.length / 8; block++) {
    const o = block * 8;
    const c0 = level.data.readUInt16LE(o), c1 = level.data.readUInt16LE(o + 2);
    const sel = level.data.readUInt32LE(o + 4);
    const p0 = rgb565(c0), p1 = rgb565(c1);
    let p2, p3;
    if (c0 > c1) {
      p2 = [0, 1, 2].map(k => Math.round((2 * p0[k] + p1[k]) / 3));
      p3 = [0, 1, 2].map(k => Math.round((p0[k] + 2 * p1[k]) / 3));
    } else {
      p2 = [0, 1, 2].map(k => Math.round((p0[k] + p1[k]) / 2));
      p3 = [0, 0, 0];
    }
    const palette = [p0, p1, p2, p3];
    const ox = (block % bx) * 4, oy = Math.floor(block / bx) * 4;
    for (let j = 0; j < 16; j++) {
      const idx = (sel >>> (j * 2)) & 3;
      const px = ox + (j % 4), py = oy + Math.floor(j / 4);
      if (px >= w || py >= h) continue;
      const i = (py * w + px) * 4;
      const p = palette[idx];
      rgba[i] = p[0]; rgba[i + 1] = p[1]; rgba[i + 2] = p[2];
      rgba[i + 3] = (alphaKeyed && c0 <= c1 && idx === 3) ? 0 : 255;
    }
  }
  return { width: w, height: h, rgba, alphaKeyed };
}

function crc32(buf) {
  let c, crc = 0xffffffff;
  for (let n = 0; n < buf.length; n++) {
    c = (crc ^ buf[n]) & 0xff;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    crc = c ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length);
  const body = Buffer.concat([Buffer.from(type, 'ascii'), data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body));
  return Buffer.concat([len, body, crc]);
}

function toPng(mip) {
  const { width, height, rgba } = mip;
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;  // bit depth
  ihdr[9] = 6;  // RGBA
  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y++) {
    raw[y * (stride + 1)] = 0; // filter: none
    rgba.copy(raw, y * (stride + 1) + 1, y * stride, (y + 1) * stride);
  }
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);
}

module.exports = { parseMip, toPng };
