// The map's brush faces and displacements as one vertex and one index buffer, cut into
// batches: faces of one material that lie near each other, with the clusters they can be
// seen from. Brush entities stand still here, so they are placed once and join the rest.
// Face, primitive and displacement rules follow WOS-Next's src/scene/world.rs and grid.rs.
import { vec3 } from 'gl-matrix';
import { Bytes, viewOf } from '../bytes.js';
import { BspFile, Face, Lump, SURF_BUMPLIGHT, SURF_HIDDEN, SURF_SKY, SURF_SKY2D } from './bsp.js';
import { Entity, Placement, placement } from './entities.js';
import { buildLightmaps, LightAtlas, LightPatch, LightRequest, PAGE } from './lightmap.js';
import { Visibility } from './visibility.js';

// Position 3f, texture 2f, light 4f (u, v, layer, step to the next bump page; layer -1: none),
// normal 4 x snorm8 (w: blend of a two-layer ground), tangent 4 x snorm8 (w: side of T), tint 4 x unorm8.
export const STRIDE = 48, WORDS = STRIDE / 4;
const MAX_VERTICES = 6_000_000, MAX_DRAWN = 4_000_000;     // faces, counted each time an entity shows them
const CELL = 1024, FINE_CELL = 256;

export interface Batch {
    material: string;           // '' for the sky's window, drawn into depth only
    flatSky: boolean;           // that window shows the far sky alone, not the 3D skybox
    first: number; count: number;
    lo: vec3; hi: vec3;
    clusters: Int32Array | null;    // null: seen from everywhere
    room: boolean;              // part of the 3D skybox's miniature
    blended: boolean;           // the entity itself is see-through
}

export interface FaceMesh { firstIndex: number; indices: number; batch: number; flags: number; displaced: boolean }

export interface WorldMesh {
    vertices: Float32Array<ArrayBuffer>;
    vertexCount: number;
    indices: Uint32Array<ArrayBuffer>;
    batches: Batch[];
    faces: (FaceMesh | null)[];     // by the map's own numbers, for overlays
    light: LightAtlas;
    lit: boolean;                   // the map was compiled with light
    room: { origin: vec3; scale: number; area: number } | null;
    hasSky: boolean;
}

// Brush entities that are only volumes. What their designers textured with tools/ is not
// drawn in any case; these are for the few textured with something else.
const VOLUMES = /^(trigger_|info_|func_(buyzone|bomb_target|hostage_rescue|ladder|useableladder|precipitation|dustmotes|dustcloud|smokevolume|occluder|areaportal|areaportalwindow|vehicleclip|clip|nav_|no_defuse|nobuild|nogrenades|fake_worldportal|croc|respawnroom|regenerate|capturezone|flagdetectionzone|proprrespawnzone|achievement|viscluster|playerghostinfected|playerinfected|simpleladder|instance|water_analog_volume|rotating_volume)|env_|point_|logic_|momentum_trigger|fog_volume|filter_|script_)/;
// These lose their angles when the game spawns them (AGENT_NOTES, P1048), and for doors
// the angles are where they open to.
const UNTURNED = /^(func_door|func_wall|func_wall_toggle|func_conveyor|func_illusionary|func_button|func_movelinear|func_water|func_water_analog)$/;

class Writer {
    public f = new Float32Array(1 << 18);
    public b = new Int8Array(this.f.buffer);
    public u = new Uint8Array(this.f.buffer);
    public n = 0;
    public room(extra: number): boolean {
        if (this.n + extra > MAX_VERTICES) return false;
        let size = this.f.length;
        while ((this.n + extra) * WORDS > size) size *= 2;
        if (size !== this.f.length) {
            const f = new Float32Array(size);
            f.set(this.f);
            this.f = f; this.b = new Int8Array(f.buffer); this.u = new Uint8Array(f.buffer);
        }
        return true;
    }
}

const snorm = (x: number) => Math.round(Math.max(-1, Math.min(1, x)) * 127);

export function aligned<T>(b: Bytes, size: number, make: (buf: ArrayBuffer, at: number, n: number) => T): T {
    const whole = b.byteOffset % size === 0 ? b : b.slice();
    return make(whole.buffer, whole.byteOffset, Math.floor(b.length / size));
}

// What a material needs known before the geometry is cut: see-through faces are sorted by
// distance, so their batches are kept small.
export type IsBlended = (material: string) => boolean;

export function buildWorld(bsp: BspFile, vis: Visibility, isBlended: IsBlended): WorldMesh {
    const faces = bsp.faces();
    const verts = aligned(bsp.lump(Lump.Vertices), 4, (b, o, n) => new Float32Array(b, o, n));
    const surf = aligned(bsp.lump(Lump.SurfEdges), 4, (b, o, n) => new Int32Array(b, o, n));
    const edges: Uint16Array | Uint32Array = bsp.wide ? aligned(bsp.lump(Lump.Edges), 4, (b, o, n) => new Uint32Array(b, o, n))
        : aligned(bsp.lump(Lump.Edges), 2, (b, o, n) => new Uint16Array(b, o, n));
    const prims = readPrimitives(bsp);
    const dispInfo = viewOf(bsp.lump(Lump.DispInfo)), dispSize = bsp.wide ? 232 : 176;
    const dispVerts = aligned(bsp.lump(Lump.DispVerts), 4, (b, o, n) => new Float32Array(b, o, n));

    const names = bsp.texInfo.map((t) => bsp.texData[t.texData]?.name ?? '');
    const lightLump = bsp.lump(Lump.Lighting);
    const requests: LightRequest[] = faces.map((f) => ({
        offset: f.style === 255 || bsp.texInfo[f.texInfo] === undefined ? -1 : f.lightOffset, w: f.lightW, h: f.lightH,
        directional: ((bsp.texInfo[f.texInfo]?.flags ?? 0) & SURF_BUMPLIGHT) !== 0,
    }));
    const light = buildLightmaps(lightLump, requests);

    // The clusters each world face is listed in.
    const seen = leafFaces(bsp, vis, faces.length);
    const room = findRoom(bsp, vis);

    const w = new Writer();
    let index = new Uint32Array(1 << 18), ni = 0;
    const drawn: { face: number; first: number; count: number; key: string; material: string; lo: vec3; hi: vec3;
        clusters: number[] | null; room: boolean; blended: boolean; flatSky: boolean }[] = [];
    let hasSky = false;

    const draw = (fi: number, entity: Entity | null, place: Placement | null) => {
        const f = faces[fi], ti = bsp.texInfo[f?.texInfo];
        if (ti === undefined || f.edges < 3 || f.edges > 4096) return;
        const name = names[f.texInfo], td = bsp.texData[ti.texData];
        if (td === undefined) return;
        const sky = (ti.flags & SURF_SKY) !== 0 || name.startsWith('tools/toolsskybox');
        if (!sky && ((ti.flags & SURF_HIDDEN) !== 0 || name === '' || (name.startsWith('tools/') && !/^tools\/tools(black|white)/.test(name)))) return;

        // The winding, and its normal from every edge: a T-junction repair can leave the
        // first three points on one line.
        const ring: number[] = [];
        for (let k = 0; k < f.edges; k++) {
            const e = surf[f.firstEdge + k];
            const vi = edges[(e < 0 ? -e : e) * 2 + (e < 0 ? 1 : 0)] * 3;
            ring.push(verts[vi], verts[vi + 1], verts[vi + 2]);
        }
        if (!ring.every(Number.isFinite)) return;
        const n = vec3.create();
        for (let k = 3; k + 3 < ring.length; k += 3) {
            const ax = ring[k + 3] - ring[0], ay = ring[k + 4] - ring[1], az = ring[k + 5] - ring[2];
            const bx = ring[k] - ring[0], by = ring[k + 1] - ring[1], bz = ring[k + 2] - ring[2];
            n[0] += ay * bz - az * by; n[1] += az * bx - ax * bz; n[2] += ax * by - ay * bx;
        }
        vec3.normalize(n, n);

        const patch = light.patches[fi];
        const tint = entity?.tint() ?? [1, 1, 1, 1];
        const tan = tangentOf(ti.s, ti.t, n);
        const first = w.n, start = ni;
        const lo = vec3.fromValues(Infinity, Infinity, Infinity), hi = vec3.fromValues(-Infinity, -Infinity, -Infinity);

        // Texture and light are laid on the undisplaced point, in the brush's own place.
        const put = (x: number, y: number, z: number, dx: number, dy: number, dz: number, blend: number, u: number, v: number, s?: number, t?: number) => {
            const at = w.n++ * WORDS, o = w.f;
            let px = x + dx, py = y + dy, pz = z + dz;
            if (place !== null) {
                const X = px, Y = py, Z = pz;
                px = place[0] * X + place[1] * Y + place[2] * Z + place[3];
                py = place[4] * X + place[5] * Y + place[6] * Z + place[7];
                pz = place[8] * X + place[9] * Y + place[10] * Z + place[11];
            }
            o[at] = px; o[at + 1] = py; o[at + 2] = pz;
            o[at + 3] = s ?? (x * ti.s[0] + y * ti.s[1] + z * ti.s[2] + ti.s[3]) / td.width;
            o[at + 4] = t ?? (x * ti.t[0] + y * ti.t[1] + z * ti.t[2] + ti.t[3]) / td.height;
            if (patch === null) o[at + 7] = -1;
            else {
                if (u < 0) {
                    u = (x * ti.lightS[0] + y * ti.lightS[1] + z * ti.lightS[2] + ti.lightS[3] - f.lightMinS) / Math.max(1, f.lightW - 1);
                    v = (x * ti.lightT[0] + y * ti.lightT[1] + z * ti.lightT[2] + ti.lightT[3] - f.lightMinT) / Math.max(1, f.lightH - 1);
                }
                lightCoord(o, at + 5, patch, u, v, light.height);
            }
            const q = at * 4 + 36;
            w.b[q] = snorm(n[0]); w.b[q + 1] = snorm(n[1]); w.b[q + 2] = snorm(n[2]); w.b[q + 3] = snorm(blend);
            w.b[q + 4] = snorm(tan[0]); w.b[q + 5] = snorm(tan[1]); w.b[q + 6] = snorm(tan[2]); w.b[q + 7] = tan[3] < 0 ? -127 : 127;
            for (let k = 0; k < 4; k++) w.u[q + 8 + k] = Math.round(tint[k] * 255);
            if (px < lo[0]) lo[0] = px; if (py < lo[1]) lo[1] = py; if (pz < lo[2]) lo[2] = pz;
            if (px > hi[0]) hi[0] = px; if (py > hi[1]) hi[1] = py; if (pz > hi[2]) hi[2] = pz;
        };
        const triangle = (a: number, b: number, c: number) => {
            if (ni + 3 > index.length) { const more = new Uint32Array(index.length * 2); more.set(index); index = more; }
            index[ni++] = first + a; index[ni++] = first + b; index[ni++] = first + c;
        };

        const displaced = f.disp >= 0 && f.disp !== 0xffff && f.edges === 4;
        const prim = displaced ? null : prims?.(f) ?? null;
        if (displaced) {
            if (!displace(f.disp, ring, put, triangle, w)) return;
            if (!smoothNormals(w, first, n, ti.s, ti.t)) { w.n = first; ni = start; return; }
        } else if (prim !== null && prim.points.length > 0) {
            if (!w.room(prim.points.length / 3)) return;
            const c = prim.coords;
            for (let k = 0, q = 0; k < prim.points.length; k += 3, q += 4) {
                if (c === null) put(prim.points[k], prim.points[k + 1], prim.points[k + 2], 0, 0, 0, 0, -1, -1);
                else put(prim.points[k], prim.points[k + 1], prim.points[k + 2], 0, 0, 0, 0,
                    // counted from the edge of the picture, not from the middle of its first sample
                    Math.max(0, c[q + 2] - 0.5 / Math.max(1, f.lightW - 1)), Math.max(0, c[q + 3] - 0.5 / Math.max(1, f.lightH - 1)), c[q], c[q + 1]);
            }
        } else {
            if (!w.room(f.edges)) return;
            for (let k = 0; k < ring.length; k += 3) put(ring[k], ring[k + 1], ring[k + 2], 0, 0, 0, 0, -1, -1);
        }
        if (!displaced) {
            const count = w.n - first;
            if (prim !== null) {
                for (let k = 0; k + 2 < prim.indices.length; k += 3) {
                    const [a, b, c] = [prim.indices[k], prim.indices[k + 1], prim.indices[k + 2]];
                    if (a < count && b < count && c < count) triangle(a, b, c);
                }
            } else for (let k = 2; k < f.edges; k++) triangle(0, k - 1, k);
        }
        if (ni === start || !Number.isFinite(lo[0] + lo[1] + lo[2] + hi[0] + hi[1] + hi[2])) { w.n = first; ni = start; return; }

        let clusters: number[] | null, inRoom: boolean;
        const listed = entity === null && !displaced ? seen(fi) : null;
        if (listed !== null && listed.length > 0) {
            clusters = listed.map((l) => vis.leafCluster[l]);
            inRoom = room !== null && listed.some((l) => vis.leafArea[l] === room.area);
        } else {
            const leaves = vis.leavesIn([lo[0] - 1, lo[1] - 1, lo[2] - 1], [hi[0] + 1, hi[1] + 1, hi[2] + 1]);
            // In no open leaf at all: sealed in stone, or in a map without a proper tree.
            clusters = leaves === null || leaves.length === 0 ? null : leaves.map((l) => vis.leafCluster[l]);
            inRoom = room !== null && leaves !== null && leaves.length > 0 && leaves.every((l) => vis.leafArea[l] === room.area);
        }
        if (sky) {
            hasSky = true;
            if (inRoom) { w.n = first; ni = start; return; }        // the miniature's own sky opens onto the far one
        }
        const flatSky = sky && ((ti.flags & SURF_SKY2D) !== 0 || name.startsWith('tools/toolsskybox2d'));
        const blended = !sky && (tint[3] < 1 || isBlended(name));
        const size = blended ? FINE_CELL : CELL;
        const cell = [0, 1, 2].map((k) => Math.floor((lo[k] + hi[k]) / 2 / size)).join();
        const who = blended && entity !== null ? entity.get('model') : '';
        drawn.push({ face: fi, first: start, count: ni - start, key: `${sky ? (flatSky ? '2' : '') : name}|${inRoom ? 1 : 0}|${who}|${cell}`,
            material: sky ? '' : name, lo, hi, clusters, room: inRoom, blended: tint[3] < 1, flatSky });
    };

    const displace = (id: number, ring: number[], put: (x: number, y: number, z: number, dx: number, dy: number, dz: number, blend: number, u: number, v: number) => void,
        triangle: (a: number, b: number, c: number) => void, out: Writer): boolean => {
        const at = id * dispSize;
        if (at + dispSize > dispInfo.byteLength) return false;
        const power = dispInfo.getInt32(at + 20, true), from = dispInfo.getInt32(at + 12, true) * 5;
        if (power < 1 || power > 5) return false;
        const n = 1 << power;
        if (from < 0 || from + (n + 1) * (n + 1) * 5 > dispVerts.length || !out.room((n + 1) * (n + 1))) return false;
        // The grid starts at the corner nearest the stored start position.
        const start = [0, 4, 8].map((k) => dispInfo.getFloat32(at + k, true));
        let nearest = 0, best = Infinity;
        for (let k = 0; k < 4; k++) {
            const d = (ring[k * 3] - start[0]) ** 2 + (ring[k * 3 + 1] - start[1]) ** 2 + (ring[k * 3 + 2] - start[2]) ** 2;
            if (d < best) { best = d; nearest = k; }
        }
        const c = [0, 1, 2, 3].map((k) => ((k + nearest) % 4) * 3);
        for (let y = 0; y <= n; y++)
            for (let x = 0; x <= n; x++) {
                const q = from + (y * (n + 1) + x) * 5, u = x / n, v = y / n;
                const base = [0, 1, 2].map((k) => {
                    const near = ring[c[0] + k] + (ring[c[3] + k] - ring[c[0] + k]) * u;
                    const far = ring[c[1] + k] + (ring[c[2] + k] - ring[c[1] + k]) * u;
                    return near + (far - near) * v;
                });
                const d = dispVerts[q + 3];
                put(base[0], base[1], base[2], dispVerts[q] * d, dispVerts[q + 1] * d, dispVerts[q + 2] * d,
                    Math.max(0, Math.min(1, dispVerts[q + 4] / 255)), u, v);
            }
        for (let y = 0; y < n; y++)
            for (let x = 0; x < n; x++) {
                const a = y * (n + 1) + x, b = a + n + 1;
                if ((x + y) % 2 === 0) { triangle(a, b, b + 1); triangle(a, b + 1, a + 1); }
                else { triangle(b, b + 1, a + 1); triangle(b, a + 1, a); }
            }
        return true;
    };

    const world = bsp.models[0];
    let budget = MAX_DRAWN;
    for (let i = 0; i < Math.min(world.faces, faces.length); i++) draw(world.firstFace + i, null, null);
    for (const e of bsp.entities) {
        const m = /^\*(\d+)$/.exec(e.get('model').trim());
        if (m === null || e.hidden || VOLUMES.test(e.classname)) continue;
        const model = bsp.models[Number(m[1])];
        if (model === undefined || model.faces > faces.length || (budget -= model.faces) < 0) continue;
        const origin = e.vector('origin') ?? [0, 0, 0];
        const angles = UNTURNED.test(e.classname) ? [0, 0, 0] : e.vector('angles') ?? [0, 0, 0];
        const still = [...origin, ...angles].every((x) => x === 0);
        const place = still ? null : placement(origin, angles);
        for (let i = 0; i < model.faces; i++) draw(model.firstFace + i, e, place);
    }

    // Faces of one batch side by side in the index buffer.
    const order = drawn.map((_, i) => i).sort((a, b) => drawn[a].key < drawn[b].key ? -1 : drawn[a].key > drawn[b].key ? 1 : a - b);
    const indices = new Uint32Array(ni);
    const batches: Batch[] = [];
    const meshes: (FaceMesh | null)[] = new Array(faces.length).fill(null);
    let key = '', to = 0;
    let clusters: Set<number> | null = null;
    const close = () => { if (batches.length > 0) batches[batches.length - 1].clusters = clusters && Int32Array.from(clusters).sort(); };
    for (const i of order) {
        const d = drawn[i];
        if (batches.length === 0 || d.key !== key) {
            close();
            key = d.key;
            clusters = new Set();
            batches.push({ material: d.material, first: to, count: 0, lo: vec3.clone(d.lo), hi: vec3.clone(d.hi), clusters: null, room: d.room, blended: d.blended, flatSky: d.flatSky });
        }
        const b = batches[batches.length - 1];
        indices.set(index.subarray(d.first, d.first + d.count), to);
        meshes[d.face] = { firstIndex: to, indices: d.count, batch: batches.length - 1,
            flags: bsp.texInfo[faces[d.face].texInfo].flags, displaced: faces[d.face].disp >= 0 && faces[d.face].disp !== 0xffff };
        to += d.count;
        b.count += d.count;
        b.blended ||= d.blended;
        vec3.min(b.lo, b.lo, d.lo);
        vec3.max(b.hi, b.hi, d.hi);
        if (d.clusters === null) clusters = null;
        else if (clusters !== null) for (const c of d.clusters) clusters.add(c);
    }
    close();
    return { vertices: w.f.subarray(0, w.n * WORDS), vertexCount: w.n, indices, batches, faces: meshes, light,
        lit: lightLump.length > 0, room, hasSky };
}

export function lightCoord(o: Float32Array, at: number, p: LightPatch, u: number, v: number, height: number): void {
    const clamp = (x: number) => Math.max(0, Math.min(1, x));
    o[at] = (p.x + 0.5 + clamp(u) * (p.w - 1)) / PAGE;
    o[at + 1] = (p.y + 0.5 + clamp(v) * (p.h - 1)) / height;
    o[at + 2] = p.layer;
    o[at + 3] = p.step / PAGE;
}

// The texture's S axis laid into the surface; w says on which side T is.
function tangentOf(s: Float32Array, t: Float32Array, n: vec3): [number, number, number, number] {
    const d = s[0] * n[0] + s[1] * n[1] + s[2] * n[2];
    const x = s[0] - n[0] * d, y = s[1] - n[1] * d, z = s[2] - n[2] * d;
    const l = Math.hypot(x, y, z) || 1;
    const cx = n[1] * z - n[2] * y, cy = n[2] * x - n[0] * z, cz = n[0] * y - n[1] * x;
    return [x / l, y / l, z / l, cx * t[0] + cy * t[1] + cz * t[2] < 0 ? -1 : 1];
}

// A displacement's normals from its neighbours in the grid, turned to the side its brush faces.
function smoothNormals(w: Writer, first: number, flat: vec3, s: Float32Array, t: Float32Array): boolean {
    const n = Math.round(Math.sqrt(w.n - first)) - 1;
    const at = (x: number, y: number) => (first + Math.max(0, Math.min(n, y)) * (n + 1) + Math.max(0, Math.min(n, x))) * WORDS;
    const v = vec3.create(), f = w.f;
    for (let y = 0; y <= n; y++)
        for (let x = 0; x <= n; x++) {
            const a = at(x - 1, y), b = at(x + 1, y), c = at(x, y - 1), d = at(x, y + 1);
            const ux = f[b] - f[a], uy = f[b + 1] - f[a + 1], uz = f[b + 2] - f[a + 2];
            const vx = f[d] - f[c], vy = f[d + 1] - f[c + 1], vz = f[d + 2] - f[c + 2];
            vec3.set(v, uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx);
            if (!Number.isFinite(v[0] + v[1] + v[2])) return false;
            vec3.normalize(v, v);
            if (vec3.squaredLength(v) === 0) vec3.copy(v, flat);
            else if (vec3.dot(v, flat) < 0) vec3.negate(v, v);
            const q = at(x, y) * 4 + 36, tan = tangentOf(s, t, v);
            w.b[q] = snorm(v[0]); w.b[q + 1] = snorm(v[1]); w.b[q + 2] = snorm(v[2]);
            w.b[q + 4] = snorm(tan[0]); w.b[q + 5] = snorm(tan[1]); w.b[q + 6] = snorm(tan[2]); w.b[q + 7] = tan[3] < 0 ? -127 : 127;
        }
    return true;
}

// Compiled triangle lists: water, and faces whose edges meet others half way. Strata also
// stores whole curved patches here, with their own points.
function readPrimitives(bsp: BspFile): ((f: Face) => { points: Float32Array; indices: ArrayLike<number>; coords: Float32Array | null } | null) | null {
    const lump = viewOf(bsp.lump(Lump.Primitives));
    if (lump.byteLength === 0) return null;
    const wide = bsp.lumpVersion(Lump.Primitives) === 1, size = wide ? 20 : 10;
    const points = aligned(bsp.lump(Lump.PrimVerts), 4, (b, o, n) => new Float32Array(b, o, n));
    const indices: Uint16Array | Uint32Array = wide ? aligned(bsp.lump(Lump.PrimIndices), 4, (b, o, n) => new Uint32Array(b, o, n))
        : aligned(bsp.lump(Lump.PrimIndices), 2, (b, o, n) => new Uint16Array(b, o, n));
    // Maps converted from other games carry texture and light coordinates of their own, four
    // floats a point; the axes of their faces do not describe the light.
    const all = bsp.primCoords === null ? null : aligned(bsp.primCoords, 4, (b, o, n) => new Float32Array(b, o, n));
    const coords = all !== null && all.length / 4 === Math.floor(points.length / 3) ? all : null;
    return (f) => {
        const p = f.firstPrim * size;
        if (f.prims !== 1 || p + size > lump.byteLength || lump.getUint8(p) !== 0) return null;      // 0: a list, not a strip
        const field = (k: number) => wide ? lump.getUint32(p + 4 * k, true) : lump.getUint16(p + 2 * k, true);
        const first = field(1), count = field(2), vert = field(3), verts = field(4);
        if (count === 0 || count % 3 !== 0 || first + count > indices.length || (vert + verts) * 3 > points.length) return null;
        return { points: points.subarray(vert * 3, (vert + verts) * 3), indices: indices.subarray(first, first + count),
            coords: coords?.subarray(vert * 4, (vert + verts) * 4) ?? null };
    };
}

function leafFaces(bsp: BspFile, vis: Visibility, faces: number): (face: number) => number[] {
    const leaves = viewOf(bsp.lump(Lump.Leaves));
    const wide = bsp.lumpVersion(Lump.Leaves) === 2, size = bsp.lumpVersion(Lump.Leaves) === 1 ? 32 : 56;
    const list: Uint16Array | Uint32Array = bsp.wide ? aligned(bsp.lump(Lump.LeafFaces), 4, (b, o, n) => new Uint32Array(b, o, n))
        : aligned(bsp.lump(Lump.LeafFaces), 2, (b, o, n) => new Uint16Array(b, o, n));
    // Counted, then filled: face -> its leaves.
    const start = new Int32Array(faces + 1);
    let into = new Int32Array(0);
    for (const fill of [false, true]) {
        const next = fill ? start.slice() : start;
        for (let i = 0; i < vis.leafCluster.length; i++) {
            if (vis.leafCluster[i] < 0) continue;
            const p = i * size;
            const first = wide ? leaves.getUint32(p + 36, true) : leaves.getUint16(p + 20, true);
            const count = wide ? leaves.getUint32(p + 40, true) : leaves.getUint16(p + 22, true);
            for (let k = first; k < Math.min(first + count, list.length); k++) {
                const f = list[k];
                if (f >= faces) continue;
                if (fill) into[next[f]++] = i; else start[f + 1]++;
            }
        }
        if (!fill) {
            for (let f = 0; f < faces; f++) start[f + 1] += start[f];
            into = new Int32Array(start[faces]);
        }
    }
    return (face) => Array.from(into.subarray(start[face], start[face + 1]));
}

// What a leaf looks onto: the planes of the sky, for light that comes from there, and how
// bright its lit surfaces are on average, for maps that store no light for models.
export interface Outlook { sky(leaf: number): number[][]; glow(leaf: number): number[] | null }

export function outlook(bsp: BspFile, vis: Visibility): Outlook {
    const faces = bsp.faces(), light = bsp.lump(Lump.Lighting), seen = leafFaces(bsp, vis, faces.length);
    const planes = viewOf(bsp.lump(Lump.Planes)), skies = new Map<number, number[][]>(), glows = new Map<number, number[]>();
    faces.forEach((f, i) => {
        if (((bsp.texInfo[f.texInfo]?.flags ?? 0) & SURF_SKY) !== 0) {
            const n = f.plane * 20;
            if (n + 16 > planes.byteLength) return;
            const plane = [0, 4, 8, 12].map((k) => planes.getFloat32(n + k, true));
            for (const l of seen(i)) { const list = skies.get(l); if (list) list.push(plane); else skies.set(l, [plane]); }
        } else if (f.style === 0 && f.lightOffset >= 4 && f.lightOffset <= light.length) {
            // The compiler leaves a face's mean in front of its samples.
            const p = f.lightOffset - 4, size = f.lightW * f.lightH, e = size * 2 ** (light[p + 3] << 24 >> 24) / 255;
            for (const l of seen(i)) {
                let g = glows.get(l);
                if (g === undefined) glows.set(l, g = [0, 0, 0, 0]);
                for (let k = 0; k < 3; k++) g[k] += light[p + k] * e;
                g[3] += size;
            }
        }
    });
    return {
        sky: (leaf) => skies.get(leaf) ?? [],
        glow: (leaf) => { const g = glows.get(leaf); return g === undefined || !(g[3] > 0) ? null : [g[0] / g[3], g[1] / g[3], g[2] / g[3]]; },
    };
}

// The miniature a sky_camera stands in: its own area of the map, shown `scale` times larger
// around the world.
function findRoom(bsp: BspFile, vis: Visibility): WorldMesh['room'] {
    const cam = bsp.entities.find((e) => e.classname === 'sky_camera'), origin = cam?.vector('origin');
    if (cam === undefined || !origin) return null;
    const area = vis.leafArea[vis.leafAt(origin[0], origin[1], origin[2])];
    if (!(area > 0)) return null;
    const start = bsp.entities.find((e) => /^info_player_(start|terrorist|counterterrorist|teamspawn)/.test(e.classname))?.vector('origin');
    if (start && vis.leafArea[vis.leafAt(start[0], start[1], start[2] + 8)] === area) return null;
    const scale = cam.number('scale', 16);
    return { origin, area, scale: scale >= 1 && scale <= 4096 ? scale : 16 };
}
