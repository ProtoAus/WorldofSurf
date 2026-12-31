// Everything a map places as a model: static props from the game lump, and entities that
// stand still. All models share one vertex and one index buffer; a model is drawn once
// for all its visible places, whose placement and light the shader reads from a texture.
import { vec3 } from 'gl-matrix';
import { BspFile, lowerPath } from '../bsp/bsp.js';
import { placement } from '../bsp/entities.js';
import { sees, Visibility } from '../bsp/visibility.js';
import { Outlook } from '../bsp/world.js';
import { Bytes, cstring, need, viewOf } from '../bytes.js';
import { MapFiles } from '../files.js';
import { Material, Materials } from '../material/materials.js';
import { materialPath } from '../material/vmt.js';
import { Gpu } from '../render/gl.js';
import { MapScene, PropLayer, SeeThrough } from '../render/scene.js';
import { INSTANCE_TEXELS } from '../render/shaders.js';
import { PropLight } from './light.js';
import { Model, MODEL_WORDS, readBaked, readModel } from './mdl.js';

const MAX_PROPS = 65536;
const MAX_VERTICES = 16_000_000, MAX_INDICES = 48_000_000, MAX_BAKED_ROWS = 8192;
const AHEAD = 64;               // baked light files on their way at once
const TABLE = 2000;             // texels a row of the instance texture: whole instances

interface Prop {
    model: string; skin: number; body: number;
    origin: number[]; angles: number[]; scale: number[];
    leaves: number[] | null;
    fade: number;                   // drawn up to this distance; 0: always
    tint: number[];
    baked: number;                  // its number in the lump, or below 0
    lightAt: number[] | null;
}

interface Part { material: Material; first: number; count: number }
interface Group {
    parts: Part[];
    ids: number[];                  // instance numbers, one after another
    spheres: Float32Array;          // centre and radius by place in `ids`
    fades: Float32Array;
    clusters: (Int32Array | null)[];
    room: Uint8Array;
}

export async function staticProps(bsp: BspFile): Promise<Prop[]> {
    const lump = await bsp.gameLump('sprp').catch(() => null);
    if (lump === null || lump.version < 4) return [];
    const b = lump.data, v = viewOf(b), version = lump.version;
    if (b.length < 8) return [];
    const models = v.getUint32(0, true);
    need(models <= 65536 && 4 + models * 128 + 4 <= b.length, 'static prop names');
    const names = Array.from({ length: models }, (_, i) => lowerPath(cstring(b, 4 + 128 * i, 128)));
    let p = 4 + models * 128;
    const leafs = v.getUint32(p, true), wide = version >= 12, leafAt = p + 4;
    p = leafAt + leafs * (wide ? 4 : 2);
    need(p + 4 <= b.length, 'static prop leaves');
    const count = v.getUint32(p, true);
    p += 4;
    if (count === 0) return [];
    // Games disagree on the record: its size is what is left, shared out.
    const size = Math.floor((b.length - p) / count);
    need(count <= MAX_PROPS && size >= 56 && size <= 256, 'static prop records');
    const out: Prop[] = [];
    for (let i = 0; i < count; i++, p += size) {
        const f = (k: number) => v.getFloat32(p + k, true);
        const three = (k: number) => [f(k), f(k + 4), f(k + 8)];
        const factor = (x: number) => (x > 0 && x <= 64 ? x : 1);
        const origin = three(0), angles = three(12), name = names[v.getUint16(p + 24, true)];
        if (name === undefined || ![...origin, ...angles].every(Number.isFinite)) continue;
        const first = v.getUint16(p + 26, true), n = v.getUint16(p + 28, true), leaves: number[] = [];
        if (!wide) for (let k = first; k < Math.min(first + n, leafs); k++) leaves.push(v.getUint16(leafAt + 2 * k, true));
        const flags = size >= 72 && version >= 10 ? v.getUint32(p + 64, true) : v.getUint8(p + 31);
        out.push({
            model: name, skin: v.getInt32(p + 32, true), body: 0, origin, angles,
            scale: version >= 12 ? three(size - 12).map(factor) : version >= 11 ? new Array(3).fill(factor(f(size - 4))) : [1, 1, 1],
            leaves: leaves.length > 0 ? leaves : null, fade: Math.max(0, f(40)) || 0, tint: [1, 1, 1, 1], baked: i,
            lightAt: (flags & 2) !== 0 ? three(44) : null,
        });
    }
    return out;
}

export function entityProps(bsp: BspFile): Prop[] {
    const out: Prop[] = [];
    for (const e of bsp.entities) {
        if (!/^(prop_(dynamic|physics|door_rotating|ragdoll|detail|static)|momentum_prop|item_|weapon_|ammo_|cycler)/.test(e.classname) || e.hidden) continue;
        const model = lowerPath(e.get('model')), origin = e.vector('origin');
        if (!model.endsWith('.mdl') || origin === null) continue;
        const scale = e.number('modelscale', 1);
        out.push({ model, skin: e.number('skin', 0), body: Math.max(0, e.number('body', 0) || e.number('setbodygroup', 0)), origin: [...origin],
            angles: [...(e.vector('angles') ?? [0, 0, 0])], scale: new Array(3).fill(scale > 0 && scale <= 64 ? scale : 1),
            leaves: null, fade: Math.max(0, e.number('fademaxdist', 0)), tint: e.tint(), baked: -1, lightAt: null });
    }
    return out;
}

class Props implements PropLayer {
    private visible = new Uint32Array(1024);

    constructor(private gpu: Gpu, private vao: WebGLVertexArrayObject, private ids: WebGLBuffer, private buffers: WebGLBuffer[],
        private textures: WebGLTexture[], private groups: Group[]) {}

    private bindInstances(at: number): void {
        const gl = this.gpu.gl;
        gl.bindBuffer(gl.ARRAY_BUFFER, this.ids);
        gl.vertexAttribIPointer(3, 1, gl.UNSIGNED_INT, 4, at * 4);
    }

    public collect(scene: MapScene, planes: Float32Array, eye: vec3, row: Uint8Array | null, room: boolean, behind: SeeThrough[]): void {
        const gl = this.gpu.gl;
        let n = 0;
        const draws: { g: Group; from: number; count: number }[] = [];
        const bounds = { lo: vec3.create(), hi: vec3.create() };
        for (const g of this.groups) {
            const from = n;
            if (n + g.ids.length > this.visible.length) {
                const more = new Uint32Array((n + g.ids.length) * 2);
                more.set(this.visible);
                this.visible = more;
            }
            for (let i = 0; i < g.ids.length; i++) {
                if ((g.room[i] !== 0) !== room) continue;
                const x = g.spheres[i * 4], y = g.spheres[i * 4 + 1], z = g.spheres[i * 4 + 2], r = g.spheres[i * 4 + 3];
                const d = Math.hypot(x - eye[0], y - eye[1], z - eye[2]);
                // Past its fade distance, or smaller than about a pixel.
                if ((g.fades[i] > 0 && d - r > g.fades[i]) || r < d * 0.0012) continue;
                let inside = true;
                for (let k = 0; k < 20 && inside; k += 4) inside = planes[k] * x + planes[k + 1] * y + planes[k + 2] * z + planes[k + 3] >= -r;
                if (!inside) continue;
                const c = g.clusters[i];
                if (!room && row !== null && c !== null) {
                    let seen = false;
                    for (let k = 0; k < c.length && !seen; k++) seen = sees(row, c[k]);
                    if (!seen) continue;
                }
                this.visible[n++] = g.ids[i];
            }
            if (n > from) draws.push({ g, from, count: n - from });
        }
        if (n === 0) return;
        gl.bindVertexArray(this.vao);
        gl.bindBuffer(gl.ARRAY_BUFFER, this.ids);
        gl.bufferData(gl.ARRAY_BUFFER, this.visible.subarray(0, n), gl.STREAM_DRAW);
        for (const { g, from, count } of draws) {
            this.bindInstances(from);
            for (const p of g.parts) {
                const m = p.material;
                if (m.pass === 'none') continue;
                const k = (this.visible[from] - g.ids[0]) * 4;
                vec3.set(bounds.lo, g.spheres[k], g.spheres[k + 1], g.spheres[k + 2]);
                vec3.copy(bounds.hi, bounds.lo);
                if (m.pass === 'solid' || m.pass === 'cutout') {
                    scene.use(m, m.pass, true, bounds);
                    this.bindTables();
                    gl.drawElementsInstanced(gl.TRIANGLES, p.count, gl.UNSIGNED_INT, p.first * 4, count);
                    scene.drawCalls++;
                    scene.drawnTriangles += p.count / 3 * count;
                } else for (let i = 0; i < count; i++) {
                    const at = (this.visible[from + i] - g.ids[0]) * 4;
                    behind.push({ distance: Math.hypot(g.spheres[at] - eye[0], g.spheres[at + 1] - eye[1], g.spheres[at + 2] - eye[2]), draw: () => {
                        gl.bindVertexArray(this.vao);
                        this.bindInstances(from + i);
                        scene.use(m, m.pass, true, bounds);
                        this.bindTables();
                        gl.drawElementsInstanced(gl.TRIANGLES, p.count, gl.UNSIGNED_INT, p.first * 4, 1);
                        scene.drawCalls++;
                        scene.drawnTriangles += p.count / 3;
                    } });
                }
            }
        }
    }

    private bindTables(): void {
        const gl = this.gpu.gl;
        this.textures.forEach((t, i) => { gl.activeTexture(gl.TEXTURE9 + i); gl.bindTexture(gl.TEXTURE_2D, t); });
    }

    public destroy(): void {
        const gl = this.gpu.gl;
        gl.deleteVertexArray(this.vao);
        for (const b of this.buffers) gl.deleteBuffer(b);
        for (const t of this.textures) gl.deleteTexture(t);
    }
}

// Lets the page draw now and then; on a slow card, not more often than it has time to.
class Pace {
    private since = performance.now();
    private allowed = 12;
    public get due(): boolean { return performance.now() - this.since > this.allowed; }
    public async rest(): Promise<void> {
        const t = performance.now();
        await new Promise<void>((resolve) => setTimeout(resolve, 0));
        this.since = performance.now();
        this.allowed = Math.max(12, Math.min(200, this.since - t));
    }
}

export async function loadProps(gpu: Gpu, bsp: BspFile, vis: Visibility, files: MapFiles, materials: Materials,
    roomArea: number, looks: Outlook, wanted: () => boolean): Promise<{ layer: PropLayer | null; missing: number }> {
    const props = [...await staticProps(bsp).catch((e) => { console.warn('The map’s static props cannot be read', e); return []; }), ...entityProps(bsp)].slice(0, MAX_PROPS);
    const wantedModels = new Map<string, { body: number; path: string; props: Prop[] }>();
    for (const p of props) {
        const key = `${p.model}|${p.body}`;
        let m = wantedModels.get(key);
        if (m === undefined) wantedModels.set(key, m = { body: p.body, path: p.model, props: [] });
        m.props.push(p);
    }

    let missing = 0;
    const pace = new Pace();
    const loaded: { model: Model; props: Prop[] }[] = [];
    await Promise.all([...wantedModels.values()].map(async (w) => {
        const stem = w.path.replace(/\.mdl$/, '');
        const [mdl, vvd, vtx] = await Promise.all([`${stem}.mdl`, `${stem}.vvd`, `${stem}.dx90.vtx`].map((p) => files.read(p)));
        if (mdl === null || vvd === null || vtx === null) { missing++; return; }
        if (pace.due) await pace.rest();
        try { loaded.push({ model: readModel(mdl, vvd, vtx, w.body), props: w.props }); } catch (e) {
            missing++;
            console.debug(`${w.path}: ${(e as Error).message}`);
        }
    }));
    if (loaded.length === 0 || !wanted()) return { layer: null, missing };

    let nv = 0, ni = 0;
    const kept = loaded.filter(({ model }) => {
        const indices = model.meshes.reduce((n, m) => n + m.indices.length, 0);
        if (nv + model.count > MAX_VERTICES || ni + indices > MAX_INDICES) { missing++; return false; }
        nv += model.count;
        ni += indices;
        return true;
    });
    const scriptOf = (model: Model, mesh: Model['meshes'][number], skin: number) => {
        const names = model.materials[mesh.skins[skin >= 0 && skin < mesh.skins.length ? skin : 0]] ?? ['__missing'];
        return names.find((n) => files.has(materialPath(n, '.vmt'))) ?? names[0];
    };
    // All at once: from a game folder each is a read of its own.
    await Promise.all(kept.flatMap(({ model, props: places }) => [...new Set(places.map((p) => p.skin))]
        .flatMap((skin) => model.meshes.filter((m) => m.indices.length > 0).map((m) => materials.get(scriptOf(model, m, skin))))));
    if (!wanted()) return { layer: null, missing };
    const vertices = new Float32Array(nv * MODEL_WORDS), indices = new Uint32Array(ni);
    const count = kept.reduce((n, k) => n + k.props.length, 0);
    const rows = Math.ceil(count * INSTANCE_TEXELS / TABLE);
    const table = new Float32Array(Math.max(1, rows) * TABLE * 4);
    let baked = new Uint8Array(2048 * 64 * 4), bakedAt = 0;
    const light = new PropLight(bsp, vis, looks);
    const groups: Group[] = [];
    let id = 0, vAt = 0, iAt = 0;
    for (const { model, props: places } of kept) {
        vertices.set(model.vertices, vAt * MODEL_WORDS);
        const parts = model.meshes.map((m) => {
            for (let k = 0; k < m.indices.length; k++) indices[iAt + k] = m.indices[k] + vAt;
            const first = iAt;
            iAt += m.indices.length;
            return { mesh: m, first };
        });
        const bySkin = new Map<number, Prop[]>();
        for (const p of places) {
            const list = bySkin.get(p.skin);
            if (list === undefined) bySkin.set(p.skin, [p]); else list.push(p);
        }
        for (const [skin, list] of bySkin) {
            const g: Group = { parts: [], ids: [], spheres: new Float32Array(list.length * 4), fades: new Float32Array(list.length), clusters: [], room: new Uint8Array(list.length) };
            for (const { mesh, first } of parts) {
                if (mesh.indices.length === 0) continue;
                const name = scriptOf(model, mesh, skin);
                g.parts.push({ material: await materials.get(name), first, count: mesh.indices.length });
            }
            // Unpacked by the workers side by side, some ahead of where they are used.
            const stored: Promise<Bytes | null>[] = [];
            const bakedFile = (p: Prop) => {
                const names = p.baked < 0 ? [] : [`sp_hdr_${p.baked}.vhv`, `sp_${p.baked}.vhv`];
                const name = (bsp.hdr ? names : names.reverse()).find((n) => files.has(n));
                return name === undefined ? Promise.resolve(null) : files.read(name);
            };
            for (let i = 0; i < list.length; i++) {
                while (stored.length < Math.min(list.length, i + AHEAD)) stored.push(bakedFile(list[stored.length]));
                const p = list[i], at = id * INSTANCE_TEXELS * 4;
                const m = placement(p.origin, p.angles, p.scale);
                table.set(m, at);
                table.set(p.tint, at + 12);
                const mid = [0, 1, 2].map((k) => (model.lo[k] + model.hi[k]) / 2);
                const put = (v: number[]) => [0, 4, 8].map((r) => m[r] * v[0] + m[r + 1] * v[1] + m[r + 2] * v[2] + m[r + 3]);
                const center = put(mid);
                const radius = Math.hypot(...[0, 1, 2].map((k) => (model.hi[k] - model.lo[k]) / 2)) * Math.max(...p.scale);
                g.spheres.set([...center, radius], i * 4);
                g.fades[i] = p.fade;
                g.ids.push(id++);
                let clusters: number[] | null = null, room = false;
                const leaves = p.leaves ?? vis.leavesIn(center.map((c) => c - radius), center.map((c) => c + radius));
                if (leaves !== null && leaves.length > 0) {
                    clusters = [...new Set(leaves.map((l) => vis.leafCluster[l]).filter((c) => c >= 0))];
                    room = roomArea > 0 && leaves.every((l) => vis.leafArea[l] === roomArea);
                }
                g.clusters.push(clusters !== null && clusters.length > 0 ? Int32Array.from(clusters) : null);
                g.room[i] = room ? 1 : 0;

                let base = -2e9;
                const file = await stored[i];
                const colours = file && readBaked(file, model);
                if (colours && bakedAt + model.count <= 2048 * MAX_BAKED_ROWS) {
                    while ((bakedAt + model.count) * 4 > baked.length) { const more = new Uint8Array(baked.length * 2); more.set(baked); baked = more; }
                    baked.set(colours, bakedAt * 4);
                    base = bakedAt - vAt;
                    bakedAt += model.count;
                }
                if (base <= -1e9) {
                    const from = p.lightAt ?? put(model.center);
                    const cube = light.at(from[0], from[1], from[2]);
                    for (let f = 0; f < 6; f++) for (let c = 0; c < 3; c++) table[at + 16 + f * 4 + c] = cube[f * 3 + c];
                }
                table[at + 19] = table[at + 23] = base;
                if (pace.due) {
                    await pace.rest();
                    if (!wanted()) return { layer: null, missing };
                }
            }
            if (g.parts.length > 0) groups.push(g);
        }
        vAt += model.count;
    }
    await materials.settled();
    if (!wanted()) return { layer: null, missing };

    const gl = gpu.gl;
    const vao = gl.createVertexArray()!;
    gl.bindVertexArray(vao);
    const vbo = gpu.buffer(gl.ARRAY_BUFFER, vertices);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 3, gl.FLOAT, false, MODEL_WORDS * 4, 0);
    gl.enableVertexAttribArray(1);
    gl.vertexAttribPointer(1, 2, gl.FLOAT, false, MODEL_WORDS * 4, 12);
    gl.enableVertexAttribArray(2);
    gl.vertexAttribPointer(2, 4, gl.BYTE, true, MODEL_WORDS * 4, 20);
    const ids = gpu.buffer(gl.ARRAY_BUFFER, 4, gl.STREAM_DRAW);
    gl.enableVertexAttribArray(3);
    gl.vertexAttribIPointer(3, 1, gl.UNSIGNED_INT, 4, 0);
    gl.vertexAttribDivisor(3, 1);
    const ebo = gpu.buffer(gl.ELEMENT_ARRAY_BUFFER, indices);
    gl.bindVertexArray(null);
    const plain = (internal: number, w: number, h: number, format: number, type: number, data: ArrayBufferView) => {
        const t = gl.createTexture()!;
        gl.bindTexture(gl.TEXTURE_2D, t);
        gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
        gl.texImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, format, type, data);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.NEAREST);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.NEAREST);
        return t;
    };
    const height = Math.max(1, Math.ceil(bakedAt / 2048));
    const textures = [
        plain(gl.RGBA32F, TABLE, Math.max(1, rows), gl.RGBA, gl.FLOAT, table),
        plain(gl.RGBA8, 2048, height, gl.RGBA, gl.UNSIGNED_BYTE, baked.length >= 2048 * height * 4 ? baked.subarray(0, 2048 * height * 4) : baked),
    ];
    return { layer: new Props(gpu, vao, ids, [vbo, ids, ebo], textures, groups), missing };
}
