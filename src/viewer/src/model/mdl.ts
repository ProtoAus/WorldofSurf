// A Source model at its finest level: the .mdl names parts and materials, the .vvd holds
// the vertices, the .dx90.vtx the triangles. Static pose only. Layouts as WOS-Next's
// src/scene/props.rs reads them.
import { Bytes, cstring, need, part, viewOf } from '../bytes.js';

export interface Mesh {
    skins: Uint16Array;         // material number by skin
    first: number;              // vertex of the model
    indices: Uint32Array;       // of the model's vertices
    bakeOrder: Uint32Array;     // which vertex each baked light sample belongs to
}

export interface Model {
    checksum: number;
    center: [number, number, number];       // where its light is taken
    materials: string[][];                  // the paths each may lie at, best first
    meshes: Mesh[];
    vertices: Float32Array<ArrayBuffer>;    // MODEL_WORDS each: position, uv, normal in 4 x snorm8
    count: number;
    lo: number[]; hi: number[]; radius: number;
}

export const MODEL_WORDS = 6;
const MAX_VERTICES = 2_000_000, MAX_INDICES = 6_000_000;
const HIDDEN = /(^|\/)(nodraw|toolsnodraw|paintclip|debugempty|no_material)$/;

export function readModel(mdl: Bytes, vvd: Bytes, vtx: Bytes, body: number): Model {
    const m = viewOf(mdl), v = viewOf(vvd), x = viewOf(vtx);
    const u = (d: DataView, at: number) => { need(at >= 0 && at + 4 <= d.byteLength, 'model is cut short'); return d.getUint32(at, true); };
    const h = (d: DataView, at: number) => { need(at >= 0 && at + 2 <= d.byteLength, 'model is cut short'); return d.getUint16(at, true); };
    const version = u(m, 4), checksum = u(m, 8);
    need(u(m, 0) === 0x54534449 && version >= 44 && version <= 49 && u(v, 0) === 0x56534449 && u(x, 0) === 7, 'model version');
    need(checksum === u(v, 8) && checksum === u(x, 16), 'model parts do not belong together');

    const roots: string[] = [];
    const tidy = (s: string) => s.toLowerCase().replace(/\\/g, '/').split('/').filter((p) => p !== '' && p !== '.').join('/');
    const textures = u(m, 204), folders = u(m, 212);
    need(textures <= 2048 && folders <= 128 && textures * folders <= 32768, 'model materials');
    for (let i = 0; i < folders; i++) roots.push(tidy(cstring(mdl, u(m, u(m, 216) + 4 * i), 512)));
    roots.push('');
    const materials: string[][] = [];
    for (let i = 0; i < textures; i++) {
        const at = u(m, 208) + 64 * i, name = tidy(cstring(mdl, at + u(m, at), 512)).replace(/\.vmt$/, '');
        materials.push(roots.map((r) => (r === '' ? name : `${r}/${name}`)));
    }

    // Vertices of the finest level; fixups say where the ones it shares with others lie.
    const stored = u(v, 16), data = part(vvd, u(v, 56), stored * 48), dv = viewOf(data);
    need(stored > 0 && stored < MAX_VERTICES, 'model size');
    let order: Uint32Array | null = null;
    const fixups = u(v, 48);
    if (fixups > 0) {
        need(fixups <= 65536, 'model fixups');
        order = new Uint32Array(stored);
        let n = 0;
        for (let i = 0; i < fixups; i++) {
            const at = u(v, 52) + 12 * i, first = u(v, at + 4), count = u(v, at + 8);
            need(first + count <= stored && n + count <= stored, 'model fixups');
            for (let k = 0; k < count; k++) order[n++] = first + k;
        }
        order = order.subarray(0, n);
    }
    const count = order?.length ?? stored;
    const vertices = new Float32Array(count * MODEL_WORDS), bytes = new Int8Array(vertices.buffer);
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    let radius = 0;
    for (let i = 0; i < count; i++) {
        const p = (order === null ? i : order[i]) * 48, q = i * MODEL_WORDS;
        for (let k = 0; k < 3; k++) {
            const c = dv.getFloat32(p + 16 + 4 * k, true);
            need(Number.isFinite(c) && Math.abs(c) < 1e6, 'model vertex');
            vertices[q + k] = c;
            if (c < lo[k]) lo[k] = c;
            if (c > hi[k]) hi[k] = c;
            bytes[q * 4 + 20 + k] = Math.round(Math.max(-1, Math.min(1, dv.getFloat32(p + 28 + 4 * k, true) || 0)) * 127);
        }
        vertices[q + 3] = dv.getFloat32(p + 40, true);
        vertices[q + 4] = dv.getFloat32(p + 44, true);
        radius = Math.max(radius, Math.hypot(vertices[q], vertices[q + 1], vertices[q + 2]));
    }

    const extra = version >= 49 ? 8 : 0;
    const refs = u(m, 220), families = Math.max(1, Math.min(256, u(m, 224)));
    const parts = u(m, 232);
    need(parts <= 64, 'model parts');
    const meshes: Mesh[] = [];
    let total = 0;
    for (let b = 0; b < parts; b++) {
        const bp = u(m, 236) + 16 * b, vb = u(x, 32) + 8 * b;
        const choices = u(m, bp + 4);
        if (choices === 0) continue;
        const pick = Math.floor(body / Math.max(1, u(m, bp + 8))) % choices;
        const model = bp + u(m, bp + 12) + 148 * pick, vm = vb + u(x, vb + 4) + 8 * pick;
        const lod = vm + u(x, vm + 4), n = u(m, model + 72);
        need(u(x, lod) === n && n <= 1024, 'model meshes');
        const base = Math.floor(u(m, model + 84) / 48);
        for (let i = 0; i < n; i++) {
            const mesh = model + u(m, model + 76) + 116 * i;
            const verts = u(m, mesh + 8), first = base + u(m, mesh + 12), ref = u(m, mesh);
            need(first + verts <= count, 'model mesh');
            const skins = new Uint16Array(families);
            for (let s = 0; s < families; s++) skins[s] = ref < refs ? h(m, u(m, 228) + 2 * (s * refs + ref)) : ref;

            const vmesh = lod + u(x, lod + 4) + 9 * i, groups = u(x, vmesh);
            need(groups <= 1024, 'model strips');
            const order: number[] = [];
            const chunks: number[] = [];
            for (let j = 0; j < groups; j++) {
                const g = vmesh + u(x, vmesh + 4) + (25 + extra) * j;
                const gv = u(x, g), lookup = g + u(x, g + 4), gi = u(x, g + 8), index = g + u(x, g + 12), strips = u(x, g + 16);
                need(gv <= 65536 && gi <= MAX_INDICES && strips <= 65536 && (total += gi) <= MAX_INDICES, 'model strips');
                const own = order.length;
                for (let k = 0; k < gv; k++) {
                    const id = h(x, lookup + 9 * k + 4);
                    need(id < verts, 'model vertex number');
                    order.push(first + id);
                }
                const at = (k: number) => { const id = h(x, index + 2 * k); need(id < gv, 'model index'); return order[own + id]; };
                for (let s = 0; s < strips; s++) {
                    const st = g + u(x, g + 20) + (27 + extra) * s;
                    const c = u(x, st), from = u(x, st + 4), kind = u(x, st + 18) & 3;
                    need(from + c <= gi, 'model strip');
                    // Older compilers leave a list that fills its group unmarked.
                    if (kind === 1 || (kind === 0 && strips === 1)) for (let k = 0; k + 2 < c; k += 3) chunks.push(at(from + k), at(from + k + 1), at(from + k + 2));
                    else if (kind === 2) for (let k = 0; k + 2 < c; k++) {
                        const a = at(from + k), d = at(from + k + 1), e = at(from + k + 2);
                        if (a !== d && a !== e && d !== e) chunks.push(...(k & 1 ? [d, a, e] : [a, d, e]));
                    }
                }
            }
            const hidden = HIDDEN.test(materials[skins[0]]?.[0] ?? '');
            meshes.push({ skins, first, indices: hidden ? new Uint32Array(0) : Uint32Array.from(chunks), bakeOrder: Uint32Array.from(order) });
        }
    }
    const center = [92, 96, 100].map((p) => m.getFloat32(p, true)) as Model['center'];
    return { checksum, center, materials, meshes, vertices, count, lo, hi, radius };
}

// Light the map's compiler stored for one prop: a colour a vertex, or three to average.
// Returns RGBA by the model's vertices, or null when it is for something else.
export function readBaked(b: Bytes, model: Model): Uint8Array | null {
    const v = viewOf(b);
    if (b.length < 40 || v.getUint32(0, true) !== 2 || v.getUint32(4, true) !== model.checksum) return null;
    const stride = v.getUint32(12, true), n = v.getUint32(20, true);
    if ((stride !== 4 && stride !== 12) || n === 0 || n > 1024 || 40 + 28 * n > b.length) return null;
    const records: [number, number][] = [];
    for (let i = 0; i < n; i++)
        if (v.getUint32(40 + 28 * i, true) === 0) records.push([v.getUint32(44 + 28 * i, true), v.getUint32(48 + 28 * i, true)]);
    const out = new Uint8Array(model.count * 4);
    for (let i = 0; i < model.meshes.length; i++) {
        const order = model.meshes[i].bakeOrder, r = records[i];
        if (r === undefined || r[0] !== order.length || r[1] + r[0] * stride > b.length) return null;
        for (let k = 0, p = r[1]; k < order.length; k++, p += stride)
            for (let c = 0; c < 3; c++)
                out[order[k] * 4 + c] = stride === 4 ? b[p + 2 - c] : (b[p + 2 - c] + b[p + 6 - c] + b[p + 10 - c]) / 3;
    }
    return out;
}
