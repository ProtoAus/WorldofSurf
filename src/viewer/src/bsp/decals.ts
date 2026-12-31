// Pictures laid on the map's surfaces: overlays, which name the faces they cover, and
// infodecals, which look for the surface next to them. Both are cut out of exactly the
// triangles the world draws and take their light. Follows WOS-Next's
// src/scene/fixtures/decals.rs.
import { vec3 } from 'gl-matrix';
import { viewOf } from '../bytes.js';
import { BspFile, Lump, SURF_NODECALS } from './bsp.js';
import { Batch, WORDS, WorldMesh } from './world.js';

const MAX_OVERLAYS = 8192, MAX_DECALS = 4096;
const MAX_WORK = 4_000_000, MAX_VERTICES = 1_000_000;       // triangles looked at, vertices made
const CONTACT = 4;              // how far from a surface an infodecal may float

export interface DecalMesh { vertices: Float32Array<ArrayBuffer>; indices: Uint32Array<ArrayBuffer>; batches: Batch[] }

// s and t run 0..1 over the picture, whatever its texture coordinates are.
interface Projector { origin: vec3; normal: vec3; s: vec3; t: vec3; uv0: number[]; uv1: number[]; triangle: boolean; depth: number }

const v3 = (x: number, y: number, z: number) => vec3.fromValues(x, y, z);
const cross = (a: vec3, b: vec3) => vec3.cross(vec3.create(), a, b);
const times = (a: vec3, k: number) => vec3.scale(vec3.create(), a, k);
const plus = (a: vec3, b: vec3) => vec3.add(vec3.create(), a, b);
const minus = (a: vec3, b: vec3) => vec3.sub(vec3.create(), a, b);
const unit = (a: vec3) => vec3.normalize(vec3.create(), a);

// Strata's wide maps have a wider texture number, `more` bytes in front of the rest, and
// since lump version 2 a colour at the end.
function overlays(bsp: BspFile): { lump: DataView; more: number; records: { p: number; name: string; count: number; order: number }[] } {
    const lump = viewOf(bsp.lump(Lump.Overlays)), version = bsp.lumpVersion(Lump.Overlays);
    const size = !bsp.wide ? 352 : version === 1 ? 356 : version === 2 ? 360 : 0;
    const records = [];
    if (size > 0) for (let p = 0; p + size <= lump.byteLength && records.length < MAX_OVERLAYS; p += size) {
        const ti = bsp.texInfo[bsp.wide ? lump.getInt32(p + 4, true) : lump.getInt16(p + 4, true)];
        const packed = lump.getUint16(p + (bsp.wide ? 8 : 6), true);
        records.push({ p, name: (ti && bsp.texData[ti.texData]?.name) ?? '', count: packed & 0x3fff, order: packed >> 14 });
    }
    return { lump, more: bsp.wide ? 4 : 0, records };
}

function overlayProjectors(v: DataView, p: number): Projector[] {
    const f = (k: number) => v.getFloat32(p + k, true);
    const normal = unit(v3(f(340), f(344), f(348)));
    let u = v3(f(288), f(300), f(312));         // the third numbers of the corners hold the axis
    u = unit(minus(u, times(normal, vec3.dot(normal, u))));
    const w = times(cross(normal, u), f(324) === 1 ? -1 : 1);
    const [a, b, c, d] = [0, 1, 2, 3].map((i) => plus(times(u, f(280 + 12 * i)), times(w, f(284 + 12 * i))));
    // a to d is the texture's S, a to b its T. Corners that make no parallelogram
    // are two triangles.
    const skewed = vec3.squaredLength(minus(minus(c, b), minus(d, a))) > 1e-4;
    const start = [f(264), f(272)], end = [f(268), f(276)], at = v3(f(328), f(332), f(336));
    const out: Projector[] = [];
    for (const [q, x, y, uv0, uv1] of [[a, d, b, start, end], [c, b, d, end, start]] as [vec3, vec3, vec3, number[], number[]][]) {
        const dx = minus(x, q), dy = minus(y, q), det = vec3.dot(dx, cross(dy, normal));
        if (!Number.isFinite(det) || Math.abs(det) < 1e-6) return [];
        out.push({ origin: plus(at, q), normal, s: times(cross(dy, normal), 1 / det), t: times(cross(normal, dx), 1 / det), uv0, uv1, triangle: skewed, depth: 0 });
        if (!skewed) break;
    }
    return out;
}

function decalProjector(at: vec3, normal: vec3, w: number, h: number, depth: number): Projector {
    // Upright on walls; on floors and ceilings right is +X.
    const right = unit(cross(Math.abs(normal[2]) > 0.999 ? v3(0, 1, 0) : v3(0, 0, 1), normal)), down = cross(right, normal);
    return { origin: minus(at, plus(times(right, w / 2), times(down, h / 2))), normal, s: times(right, 1 / w), t: times(down, 1 / h),
        uv0: [0, 0], uv1: [1, 1], triangle: false, depth };
}

export function buildDecals(bsp: BspFile, mesh: WorldMesh, sizeOf: (material: string) => [number, number] | null): DecalMesh {
    let out = new Float32Array(1 << 16), n = 0, work = MAX_WORK;
    const indices: number[] = [], batches: Batch[] = [];
    const src = mesh.vertices, bytes = new Int8Array(src.buffer, src.byteOffset);

    // A corner is its place in the picture (s, t, height), then a whole vertex's words.
    const clip = (poly: number[][], axis: number, sign: number, offset: number): number[][] => {
        const kept: number[][] = [];
        for (let i = 0; i < poly.length; i++) {
            const a = poly[(i + poly.length - 1) % poly.length], b = poly[i];
            const da = (axis < 0 ? a[0] + a[1] : a[axis]) * sign + offset, db = (axis < 0 ? b[0] + b[1] : b[axis]) * sign + offset;
            if ((da < 0 && db > 0) || (da > 0 && db < 0)) {
                const [p, q, dp, dq] = da > 0 ? [a, b, da, db] : [b, a, db, da], k = dp / (dp - dq);
                kept.push(p.map((x, j) => (j < 3 + 7 ? x + (q[j] - x) * k : x)));      // position, picture and light run on
            }
            if (db >= 0) kept.push(b);
        }
        return kept;
    };
    const cut = (first: number, count: number, p: Projector) => {
        for (let i = first; i < first + count; i += 3) {
            const at = [0, 1, 2].map((k) => mesh.indices[i + k] * WORDS);
            const c = at.map((a) => v3(src[a], src[a + 1], src[a + 2]));
            if (vec3.dot(cross(minus(c[2], c[0]), minus(c[1], c[0])), p.normal) <= 0) continue;
            let poly = at.map((a, k) => {
                const d = minus(c[k], p.origin);
                return [vec3.dot(d, p.s), vec3.dot(d, p.t), vec3.dot(d, p.normal), ...src.subarray(a, a + WORDS)];
            });
            poly = clip(clip(poly, 0, 1, 0), 1, 1, 0);
            poly = p.triangle ? clip(poly, -1, -1, 1) : clip(clip(poly, 0, -1, 1), 1, -1, 1);
            if (p.depth > 0) poly = clip(clip(poly, 2, -1, p.depth), 2, 1, p.depth);
            if (poly.length < 3 || n + poly.length > MAX_VERTICES) continue;
            while ((n + poly.length) * WORDS > out.length) { const more = new Float32Array(out.length * 2); more.set(out); out = more; }
            const base = n;
            poly.forEach((q, j) => {
                const to = n++ * WORDS;
                // The packed words are copied from the map itself: as numbers they could be
                // changed on the way.
                const from = (at[Math.min(j, 2)] + 9) * 4, b = new Int8Array(out.buffer);
                for (let k = 0; k < 7; k++) out[to + k] = q[3 + k];
                out[to + 3] = p.uv0[0] + q[0] * (p.uv1[0] - p.uv0[0]);
                out[to + 4] = p.uv0[1] + q[1] * (p.uv1[1] - p.uv0[1]);
                out[to + 7] = src[at[0] + 7]; out[to + 8] = src[at[0] + 8];
                for (let k = 0; k < 12; k++) b[to * 4 + 36 + k] = bytes[from + k];
            });
            for (let k = 2; k < poly.length; k++) indices.push(mesh.vertexCount + base, mesh.vertexCount + base + k - 1, mesh.vertexCount + base + k);
        }
    };
    const finish = (material: string, first: number, on: number[]) => {
        const count = indices.length - first;
        if (count === 0) return;
        const lo = v3(Infinity, Infinity, Infinity), hi = v3(-Infinity, -Infinity, -Infinity);
        for (let i = first; i < indices.length; i++) {
            const a = (indices[i] - mesh.vertexCount) * WORDS, q = v3(out[a], out[a + 1], out[a + 2]);
            vec3.min(lo, lo, q);
            vec3.max(hi, hi, q);
        }
        const from = on.map((b) => mesh.batches[b]);
        const clusters = from.some((b) => b.clusters === null) ? null : Int32Array.from(new Set(from.flatMap((b) => [...b.clusters!])));
        batches.push({ material, first: mesh.indices.length + first, count, lo, hi, clusters, room: from[0].room, blended: false, flatSky: false });
    };

    const { lump, more, records } = overlays(bsp);
    records.sort((a, b) => a.order - b.order);
    for (const { p, name, count } of records) {
        if (name === '' || count > 64) continue;
        const projectors = overlayProjectors(lump, p + more);
        const first = indices.length, on: number[] = [];
        for (let i = 0; i < count; i++) {
            const f = mesh.faces[lump.getInt32(p + more + 8 + 4 * i, true)];
            if (!f || (work -= f.indices / 3) < 0) continue;
            on.push(f.batch);
            for (const q of projectors) cut(f.firstIndex, f.indices, q);
        }
        finish(name, first, on);
    }

    const spots = bsp.entities.filter((e) => e.classname === 'infodecal' && e.get('targetname') === '' && e.vector('origin') !== null).slice(0, MAX_DECALS);
    for (const e of spots) {
        const at = e.vector('origin')!, name = e.get('texture').toLowerCase().replace(/\\/g, '/');
        const dims = sizeOf(name);
        if (dims === null) continue;
        const near = (r: number) => mesh.faces.filter((f) => {
            if (f === null || (f.flags & SURF_NODECALS) !== 0) return false;
            const b = mesh.batches[f.batch];
            return b.material !== '' && [0, 1, 2].every((k) => at[k] >= b.lo[k] - r && at[k] <= b.hi[k] + r);
        });
        // The surface the point rests on: its foot must lie in the triangle.
        let hit: { at: vec3; normal: vec3; displaced: boolean } | null = null, best = CONTACT;
        for (const f of near(CONTACT)) {
            if ((work -= f!.indices / 3) < 0) break;
            for (let i = f!.firstIndex; i < f!.firstIndex + f!.indices; i += 3) {
                const c = [0, 1, 2].map((k) => { const a = mesh.indices[i + k] * WORDS; return v3(src[a], src[a + 1], src[a + 2]); });
                const normal = unit(cross(minus(c[2], c[0]), minus(c[1], c[0]))), d = vec3.dot(minus(at, c[0]), normal);
                if (Math.abs(d) > best || vec3.squaredLength(normal) < 0.9) continue;
                if ([0, 1, 2].every((k) => vec3.dot(cross(minus(c[(k + 1) % 3], c[k]), minus(at, c[k])), normal) <= 0.001)) {
                    best = Math.abs(d);
                    hit = { at: minus(at, times(normal, d)), normal, displaced: f!.displaced };
                }
            }
        }
        if (hit === null) continue;
        const depth = hit.displaced ? Math.min(...dims) / 2 : 0.125, p = decalProjector(hit.at, hit.normal, dims[0], dims[1], depth);
        const first = indices.length, on: number[] = [];
        for (const f of near(Math.hypot(dims[0], dims[1]) / 2)) {
            if (f!.displaced !== hit.displaced || (work -= f!.indices / 3) < 0) continue;
            const before = indices.length;
            cut(f!.firstIndex, f!.indices, p);
            if (indices.length > before) on.push(f!.batch);
        }
        finish(name, first, on);
    }
    return { vertices: out.subarray(0, n * WORDS), indices: Uint32Array.from(indices), batches };
}

// The materials the decals of a map will ask for.
export function decalMaterials(bsp: BspFile): Set<string> {
    const names = new Set<string>();
    for (const r of overlays(bsp).records) names.add(r.name);
    for (const e of bsp.entities) if (e.classname === 'infodecal') names.add(e.get('texture').toLowerCase().replace(/\\/g, '/'));
    names.delete('');
    return names;
}
