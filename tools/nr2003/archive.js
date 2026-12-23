const fs = require('fs');
const path = require('path');

function parseArchive(buf) {
  let pos = 0;
  const seen = new Map();
  const classes = new Map();
  function need(n) { if (pos + n > buf.length) throw new Error('EOF at ' + pos + ' need ' + n + ' len ' + buf.length); }
  function u8() { need(1); return buf[pos++]; }
  function i8() { need(1); return buf.readInt8(pos++); }
  function u16() { need(2); const v = buf.readUInt16LE(pos); pos += 2; return v; }
  function u32() { need(4); const v = buf.readUInt32LE(pos); pos += 4; return v; }
  function i32() { need(4); const v = buf.readInt32LE(pos); pos += 4; return v; }
  function f32() { need(4); const v = buf.readFloatLE(pos); pos += 4; return v; }
  function f64() { need(8); const v = buf.readDoubleLE(pos); pos += 8; return v; }
  function f64n(n) { const a = []; for (let i = 0; i < n; i++) a.push(f64()); return a; }
  function f32n(n) { const a = []; for (let i = 0; i < n; i++) a.push(f32()); return a; }
  function pbytes() { const n = u32(); if (n === 0) return null; need(n); const d = buf.slice(pos, pos + n); pos += n; return d; }
  function str() { const d = pbytes(); return d === null ? null : d.toString('latin1').replace(/\0$/, ''); }
  function ponly() { return u32(); }
  function darr() { const d = pbytes(); if (d === null) return null; if (d.length % 8) throw new Error('darr len ' + d.length); const out = []; for (let i = 0; i < d.length; i += 8) out.push(d.readDoubleLE(i)); return out; }
  function u32arr() { const d = pbytes(); if (d === null) return null; if (d.length % 4) throw new Error('u32arr len ' + d.length); const out = []; for (let i = 0; i < d.length; i += 4) out.push(d.readUInt32LE(i)); return out; }
  function bytes(n) { need(n); const d = buf.slice(pos, pos + n); pos += n; return d; }
  function rawTag(n) { const d = bytes(n); return d.toString('hex'); }

  function nodeBase(o) {
    o.node_version = u32();
    o.name = str();
    if (o.node_version !== 1) throw new Error(o.cname + ': node version ' + o.node_version + ' at ' + pos);
  }
  function sceneBase(o) { nodeBase(o); o.scene_version = u32(); }
  function transformBase(o) { sceneBase(o); o.tb_version = u32(); o.bounds = f64n(6); }
  function childrenList(o, countProp, hasArrProp, field) {
    o[countProp] = u32();
    const arr = ponly();
    o[hasArrProp] = arr !== 0;
    o[field] = [];
    if (o[hasArrProp]) for (let i = 0; i < o[countProp]; i++) o[field].push(readObj());
  }
  function readObjectRef() { return readObj(); }

  function geomLaneInfo(g) {
    if (g && g.cname === 'AppearanceDescriptor') {
      const t = g.textures || [];
      const pres = [!!t[0], !!t[1], !!t[3], !!t[2], !!t[4], !!t[5]];
      const hasLanes = pres[0] || pres[1] || pres[3] || pres[2] || pres[5];
      return { hasLanes, pres, forced: 0 };
    }
    return { hasLanes: false, pres: [false, false, false, false, false, false], forced: 0 };
  }

  function readChannels() {
    const version = i32();
    const slots = new Array(24).fill(null);
    for (let i = 0; i < 4; i++) slots[i] = darr();
    const start = version < 3 ? 8 : 4;
    for (let i = start; i < 24; i++) slots[i] = darr();
    return { version, slots };
  }

  function readObj() {
    const id = u32();
    if (id === 0) return null;
    if (seen.has(id)) return seen.get(id);
    const cid = u32();
    if (!classes.has(cid)) classes.set(cid, str());
    const cname = classes.get(cid);
    const o = { id, cid, cname };
    seen.set(id, o);
    const start = pos;
    if (process.env.NR_DEBUG && pos > Number(process.env.NR_DEBUG_FROM || 0)) console.log('OBJ', id, cname, 'at', pos);
    switch (cname) {
      case 'EmptyDescriptor':
        nodeBase(o);
        break;
      case 'GroupDescriptor':
        transformBase(o);
        o.version = u32();
        childrenList(o, 'child_count', 'has_child_array', 'child_nodes');
        break;
      case 'LodSwitchDescriptor':
        transformBase(o);
        o.version = i32();
        o.child_count = u32();
        o.center = f64n(3);
        o.flag = o.version > 1 ? u8() : 0;
        o.distances = darr();
        o.has_child_array = ponly() !== 0;
        o.child_nodes = [];
        if (o.has_child_array) for (let i = 0; i < o.child_count; i++) o.child_nodes.push(readObj());
        break;
      case 'StateSwitchDescriptor':
        transformBase(o);
        o.version = i32();
        o.variable_name = str();
        o.flag = o.version >= 2 ? u8() : 0;
        o.child_count = u32();
        o.default_value = f64();
        o.thresholds = darr();
        o.has_child_array = ponly() !== 0;
        o.child_nodes = [];
        if (o.has_child_array) for (let i = 0; i < o.child_count; i++) o.child_nodes.push(readObj());
        break;
      case 'TransformDescriptor':
      case 'BillboardDescriptor':
      case 'AnimatedTransformDescriptor':
        transformBase(o);
        o.version = u32();
        o.translation = f64n(3);
        o.euler = f64n(3);
        o.child = readObj();
        if (cname === 'AnimatedTransformDescriptor') {
          o.anim_version = u32();
          o.scalar_name = str();
          o.key_count = u32();
          const raw = pbytes();
          o.keys_raw_len = raw ? raw.length : 0;
        }
        break;
      case 'SelfLightingDescriptor':
        transformBase(o);
        o.version = u32();
        o.flags = [u8(), u8(), u8()];
        o.params = f64n(9);
        o.child = readObj();
        break;
      case 'ShapeDescriptor':
        sceneBase(o);
        o.version = u32();
        o.appearance = readObj();
        o.geometry = readObj();
        break;
      case 'TextureDescriptor':
        nodeBase(o);
        o.version = i32();
        o.filename = str();
        o.flag = o.version >= 2 ? u8() : 0;
        break;
      case 'AppearanceDescriptor':
        nodeBase(o);
        o.version = i32();
        o.textures = [];
        for (let i = 0; i < 6; i++) o.textures.push(readObj());
        o.textures.push(o.version >= 2 ? readObj() : null);
        o.ambient = f64n(3);
        o.diffuse = f64n(3);
        o.specular = f64n(3);
        o.shininess = f64();
        o.reflectivity = f64();
        o.opacity = f64();
        o.flags = u32();
        break;
      case 'GeometryDescriptor':
        nodeBase(o);
        o.version = u32();
        o.vertex_list = readObj();
        o.primitives = readObj();
        break;
      case 'TriListDescriptor':
      case 'TriStripDescriptor':
      case 'TriFanDescriptor':
        nodeBase(o);
        o.prim_base_version = u32();
        o.next_prim = readObj();
        o.version = u32();
        o.index_count = u32();
        o.indices = u32arr();
        break;
      case 'PlainVertexListDescriptor':
        nodeBase(o);
        o.vl_base_version = u32();
        o.version = u32();
        o.vertex_count = u32();
        o.planes = [];
        for (let i = 0; i < 7; i++) o.planes.push(darr());
        o.channels = readChannels();
        break;
      case 'TextureCoordsDescriptor':
        nodeBase(o);
        o.version = u32();
        o.vertex_count = u32();
        o.channels = readChannels();
        break;
      case 'TSODescriptor':
        nodeBase(o);
        o.version = i32();
        o.filename = str();
        o.extra_name = o.version >= 2 ? str() : null;
        o.flag = o.version >= 3 ? u8() : 0;
        break;
      case 'TSOReferenceDescriptor':
        nodeBase(o);
        o.version = i32();
        o.transform = f64n(6);
        o.tso = readObj();
        o.flags = 0;
        o.absent_record = 1;
        o.record_raw = null;
        o.rows_raw = null;
        if (o.version > 1) {
          let transferRows = true;
          if (o.version === 2 || o.version === 3) { if (o.version === 2) transferRows = false; }
          else o.flags = u32();
          o.absent_record = u8();
          if (o.absent_record === 0 || o.version < 5) o.record_raw = bytes(0x2c);
          if (transferRows) {
            o.row_count = u32();
            if (o.row_count > 0) o.rows_raw = bytes(o.row_count * 0x28);
          }
        }
        o.tag = o.version >= 6 ? str() : null;
        break;
      case 'TrackDescriptor': {
        nodeBase(o);
        o.version = i32();
        o.seg_count = u32();
        // Version 8 stores three scale doubles + flags; older versions carry
        // retired double fields that still have to be consumed from the stream.
        if (o.version >= 3) {
          o.flag30 = u8();
          if (o.version >= 8) {
            o.params = f64n(3);
            o.field2c = i32();
          } else {
            const retired = 5 + (o.version >= 5 ? 8 : 0) + (o.version >= 6 ? 8 : 0);
            for (let i = 0; i < retired; i++) f64();
          }
        } else { o.flag30 = 0; }
        if (o.version >= 7) {
          o.records49_count = u32();
          if (o.records49_count > 0) {
            o.records49_ptronly = ponly();
            o.records49 = bytes(o.records49_count * 0x30);
          }
        }
        if (o.version === 2 || o.version > 3) o.child24 = readObj();
        if (o.version === 2 || o.version > 3) {
          o.count1c = u32();
          if (o.count1c > 0) { ponly(); o.list1c = []; for (let i = 0; i < o.count1c; i++) o.list1c.push(readObj()); }
        }
        o.count14 = u32();
        if (o.count14 > 0) { ponly(); o.list14 = []; for (let i = 0; i < o.count14; i++) o.list14.push(readObj()); }
        if (o.seg_count > 0) { ponly(); o.segments = []; for (let i = 0; i < o.seg_count; i++) o.segments.push(readObj()); }
        break;
      }
      case 'TrackDetailDescriptor': {
        nodeBase(o);
        o.version = i32();
        o.child = readObj();
        o.f10 = f64(); o.f18 = f64(); o.f28 = f64(); o.f20 = f64(); o.f30 = f64();
        o.buf38 = pbytes();
        o.buf3c = pbytes();
        break;
      }
      case 'SegmentDescriptor': {
        nodeBase(o);
        o.version = u32();
        o.lanes = [];
        for (let lane = 0; lane < 3; lane++) {
          const cnt = u32();
          const list = [];
          if (cnt > 0) { ponly(); for (let i = 0; i < cnt; i++) list.push(readObj()); }
          o.lanes.push({ count: cnt, list });
        }
        o.idx = i32();
        o.f10 = bytes(8); o.f18 = bytes(8); o.f20 = bytes(8); o.f28 = bytes(8); o.f30 = bytes(8); o.f38 = bytes(8);
        o.b40 = u8(); o.b41 = u8();
        // Version 1 omits both trailing record arrays.
        if (o.version >= 2) {
          o.rec5a_count = u32();
          if (o.rec5a_count > 0) { ponly(); o.rec5a = bytes(o.rec5a_count * 12); }
          o.rec5e_count = u32();
          if (o.rec5e_count > 0) { ponly(); o.rec5e = bytes(o.rec5e_count * 16); }
        }
        break;
      }
      case 'X_SectionDescriptor': {
        nodeBase(o);
        o.version = i32();
        // Before version 3 the lateral/camber values were doubles.
        const sf = () => (o.version < 3 ? f64() : f32());
        o.f0c = sf(); o.f15 = f64(); o.f1d = sf(); o.f10 = sf(); o.f25 = f64(); o.f2d = sf();
        o.b14 = o.version >= 2 ? u8() : 0;
        o.extra = [];
        if (o.version > 2) {
          for (const off of [0x35, 0x40]) {
            const present = u8();
            const rec = { present };
            if (present !== 0) { rec.a = u32(); rec.b = u32(); }
            if (present === 2) { rec.c = u8(); rec.d = u8(); }
            o.extra.push(rec);
          }
        }
        break;
      }
      case 'F_SectionDescriptor': {
        nodeBase(o);
        o.version = i32();
        const sf = () => (o.version < 5 ? f64() : f32());
        o.f0c = sf(); o.f10 = sf();
        o.b14 = o.version >= 3 ? u8() : 0;
        o.f19 = o.version >= 4 ? u32() : 1;
        o.f15 = u32();
        o.geometry = readObj();
        const g = o.geometry;
        const info = geomLaneInfo(g);
        o.laneData = [];
        if (info.hasLanes) {
          o.vertex_list = readObj();
          if (o.version !== 1) {
            const readLane = (lane) => {
              if (!info.pres[lane]) return;
              const flag = u8();
              const rec = { lane, flag };
              if (flag === 0) {
                rec.pairs = [];
                for (let k = 0; k < 2; k++) rec.pairs.push({ b: u8(), x: f64() });
                rec.xyz = f64n(3);
              }
              o.laneData.push(rec);
            };
            readLane(0); readLane(1);
            if (info.forced === 0) readLane(2);
            readLane(3); readLane(4); readLane(5);
          }
        }
        break;
      }
      case 'W_SectionDescriptor': {
        nodeBase(o);
        o.version = i32();
        const sf = () => (o.version < 6 ? f64() : f32());
        o.f0c = sf(); o.f10 = sf();
        o.b14 = o.version >= 3 ? u8() : 0;
        o.f55 = o.version >= 4 ? u32() : 1;
        o.h1 = f64n(2); // 0x15, 0x1d
        o.h2 = f64n(4); // 0x25..0x3d
        o.f45 = i32();
        o.f49 = o.version >= 7 ? u32() : 0;
        if (o.f49 === 1) o.block49 = bytes(0x28);
        o.f51 = u32();
        o.rowCount = o.version >= 5 ? u32() : 1;
        o.rows = [];
        for (let ri = 0; ri < o.rowCount; ri++) {
          const row = { f28: o.version >= 5 ? bytes(8) : Buffer.alloc(0), cols: [] };
          for (let col = 0; col < 5; col++) {
            const go = readObj();
            let vl = null;
            const c = { geom: go };
            const info = geomLaneInfo(go);
            if (info.hasLanes) {
              vl = readObj();
              c.vl = vl;
              if (o.version > 1) {
                const readLane = (li) => {
                  if (!info.pres[li]) return;
                  const present = u8();
                  if (present !== 0) return;
                  const vals = [];
                  for (let w = 0; w < 2; w++) { const bb = u8(); const x = f64(); const y = f64(); vals.push({ bb, x, y }); }
                  c['lane' + li] = vals;
                };
                readLane(0); readLane(1);
                if (info.forced === 0) readLane(2);
                readLane(3); readLane(4); readLane(5);
              }
            }
            row.cols.push(c);
          }
          o.rows.push(row);
        }
        break;
      }
      default:
        throw new Error('Unknown class ' + cname + ' id ' + id + ' at pos ' + start);
    }
    o.end = pos;
    o.byteLen = pos - start;
    return o;
  }

  const root = readObj();
  return { root, objs: [...seen.values()], pos, size: buf.length };
}

module.exports = { parseArchive };
