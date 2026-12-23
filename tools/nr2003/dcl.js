const fs = require('fs');
// evaluate tables
const tablesSrc = fs.readFileSync(__dirname + '/dcl_tables.js', 'utf8');
const names = ['_DIST_BITS', '_DIST_CODES', '_LEN_EXTRA', '_LEN_BASE', '_LEN_BITS', '_LEN_CODES', '_LIT_BITS', '_LIT_CODES'];
const T = {};
new Function('T', tablesSrc + '\n' + names.map(n => 'T.' + n + '=' + n + ';').join('\n'))(T);

function buildLookup(bits, codes) {
  const table = new Array(256).fill(0);
  for (let idx = bits.length - 1; idx >= 0; idx--) {
    const stride = 1 << bits[idx];
    let val = codes[idx];
    while (val < 256) { table[val] = idx; val += stride; }
  }
  return table;
}
const DIST_LOOKUP = buildLookup(T._DIST_BITS, T._DIST_CODES);
const LEN_LOOKUP = buildLookup(T._LEN_BITS, T._LEN_CODES);
function buildAscii() {
  const litBits = T._LIT_BITS.slice();
  const main = new Array(256).fill(0), s4 = new Array(256).fill(0), s6 = new Array(128).fill(0), s8 = new Array(256).fill(0);
  for (let idx = 255; idx >= 0; idx--) {
    const code = T._LIT_CODES[idx];
    let b = litBits[idx];
    let val, target, limit;
    if (b <= 8) { val = code; target = main; limit = 256; }
    else if (code & 0xFF) {
      main[code & 0xFF] = 0xFF;
      if (code & 0x3F) { b -= 4; litBits[idx] = b; val = code >> 4; target = s4; limit = 256; }
      else { b -= 6; litBits[idx] = b; val = code >> 6; target = s6; limit = 128; }
    } else { b -= 8; litBits[idx] = b; val = code >> 8; target = s8; limit = 256; }
    const stride = 1 << b;
    while (val < limit) { target[val] = idx; val += stride; }
  }
  return { litBits, main, s4, s6, s8 };
}
const A = buildAscii();

function explode(data, expectedSize) {
  const n = data.length;
  if (n < 4) throw new Error('short');
  const mode = data[0], dictBits = data[1];
  if (mode !== 0 && mode !== 1) throw new Error('mode ' + mode);
  if (![4, 5, 6].includes(dictBits)) throw new Error('dictbits ' + dictBits);
  const dictMask = (1 << dictBits) - 1;
  const out = [];
  let pos = 2, bitbuf = 0, nbits = 0;
  const fill = () => { while (nbits < 24 && pos < n) { bitbuf = (bitbuf | (data[pos] << nbits)) >>> 0; nbits += 8; pos++; } };
  while (true) {
    fill();
    if (nbits < 1) throw new Error('eof before EOS');
    const isMatch = bitbuf & 1;
    bitbuf = bitbuf >>> 1; nbits -= 1;
    if (!isMatch) {
      if (mode === 0) {
        if (nbits < 8) throw new Error('eof binlit');
        out.push(bitbuf & 0xFF);
        bitbuf = bitbuf >>> 8; nbits -= 8;
      } else {
        if (nbits < 16 && pos < n) fill();
        const low8 = bitbuf & 0xFF;
        let val = 0;
        if (low8) {
          val = A.main[low8];
          if (val === 0xFF) {
            if (low8 & 0x3F) {
              if (nbits < 4) throw new Error('eof asciilit4');
              bitbuf = bitbuf >>> 4; nbits -= 4;
              val = A.s4[bitbuf & 0xFF];
            } else {
              if (nbits < 6) throw new Error('eof asciilit6');
              bitbuf = bitbuf >>> 6; nbits -= 6;
              val = A.s6[bitbuf & 0x7F];
            }
          }
        } else {
          if (nbits < 8) throw new Error('eof asciilit8');
          bitbuf = bitbuf >>> 8; nbits -= 8;
          val = A.s8[bitbuf & 0xFF];
        }
        const cbits = A.litBits[val];
        if (nbits < cbits) throw new Error('eof asciilit consume nbits=' + nbits + ' need=' + cbits + ' out=' + out.length);
        bitbuf = bitbuf >>> cbits; nbits -= cbits;
        out.push(val);
      }
    } else {
      const idx = LEN_LOOKUP[bitbuf & 0xFF];
      const lbits = T._LEN_BITS[idx];
      if (nbits < lbits) throw new Error('eof len code');
      bitbuf = bitbuf >>> lbits; nbits -= lbits;
      const ebits = T._LEN_EXTRA[idx];
      let rawLen;
      if (ebits) {
        if (nbits < ebits) fill();
        if (nbits < ebits) throw new Error('eof len extra');
        const extra = bitbuf & ((1 << ebits) - 1);
        bitbuf = bitbuf >>> ebits; nbits -= ebits;
        rawLen = T._LEN_BASE[idx] + extra;
      } else rawLen = idx;
      if (rawLen === 517) break;
      const copyLen = rawLen + 2;
      while (nbits < 16 && pos < n) { bitbuf = (bitbuf | (data[pos] << nbits)) >>> 0; nbits += 8; pos++; }
      const distHi = DIST_LOOKUP[bitbuf & 0xFF];
      const dbits = T._DIST_BITS[distHi];
      if (nbits < dbits) throw new Error('eof dist code');
      bitbuf = bitbuf >>> dbits; nbits -= dbits;
      let distance;
      if (copyLen === 2) {
        if (nbits < 2) throw new Error('eof dist2');
        distance = ((distHi << 2) | (bitbuf & 3)) + 1;
        bitbuf = bitbuf >>> 2; nbits -= 2;
      } else {
        if (nbits < dictBits) throw new Error('eof dist');
        distance = ((distHi << dictBits) | (bitbuf & dictMask)) + 1;
        bitbuf = bitbuf >>> dictBits; nbits -= dictBits;
      }
      const outLen = out.length;
      if (distance > outLen) throw new Error('bad dist ' + distance + ' > ' + outLen);
      const src = outLen - distance;
      if (distance >= copyLen) {
        for (let k = 0; k < copyLen; k++) out.push(out[src + k]);
      } else {
        for (let k = 0; k < copyLen; k++) out.push(out[src + (k % distance)]);
      }
    }
  }
  if (expectedSize !== undefined && out.length !== expectedSize) throw new Error('size mismatch got ' + out.length + ' expected ' + expectedSize);
  return Buffer.from(out);
}

function parseDat(buf) {
  const rawCount = buf.readInt16LE(0);
  if (rawCount > 0) throw new Error('v1 unsupported');
  const count = -rawCount;
  const tableBytes = buf.readUInt32LE(2);
  const extraHeader = buf.readUInt32LE(6);
  const table = buf.slice(10, 10 + tableBytes);
  const entries = [];
  let cur = 0;
  for (let i = 0; i < count; i++) {
    const f0 = table[cur], f1 = table[cur + 1];
    const usz = table.readUInt32LE(cur + 2), csz = table.readUInt32LE(cur + 6), off = table.readUInt32LE(cur + 10), nl = table[cur + 14];
    const name = table.slice(cur + 15, cur + 15 + nl).toString('latin1');
    const stride = nl + 16;
    entries.push({ name, f0, f1, usz, csz, off, method: f1 & 7 });
    cur += stride;
  }
  return { count, tableBytes, extraHeader, entries };
}

function readEntry(buf, e) {
  const raw = buf.slice(e.off, e.off + e.csz);
  if ((e.f1 & 7) === 0) return raw;
  if ((e.f1 & 7) === 2) return explode(raw, e.usz);
  throw new Error('unknown method ' + (e.f1 & 7));
}

module.exports = { explode, parseDat, readEntry };
