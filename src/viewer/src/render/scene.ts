// A map on the graphics card, and how a frame of it is drawn: the far sky, the 3D
// skybox's miniature, the windows onto both, solid surfaces, then see-through ones from
// back to front. Only what the map's visibility and the view let through is drawn.
import { mat4, vec3 } from 'gl-matrix';
import { BspFile } from '../bsp/bsp.js';
import { PAGE } from '../bsp/lightmap.js';
import { sees, Visibility } from '../bsp/visibility.js';
import { DecalMesh } from '../bsp/decals.js';
import { Batch, STRIDE, WorldMesh } from '../bsp/world.js';
import { Feature, Material, Materials, Pass, Slot, Texture } from '../material/materials.js';
import { Exposure } from './exposure.js';
import { boxInside, Camera, clipFrom, planesOf } from './camera.js';
import { Gpu, Program } from './gl.js';
import { Fog, WorldFog, fogOf } from './fog.js';
import { Grade } from './grade.js';
import { DEPTH_FRAGMENT, LIQUID_FRAGMENT, PROP_ATTRIBUTES, PROP_VERTEX, SKY_FRAGMENT, SKY_VERTEX, SURFACE_FRAGMENT, WORLD_ATTRIBUTES, WORLD_VERTEX } from './shaders.js';

export interface FrameView { camera: Camera; fovY: number; aspect: number; seconds: number }

const NEAR = 4;
const SLOTS = ['u_Base', 'u_Light', 'u_Normal', 'u_Base2', 'u_BlendMap', 'u_Detail', 'u_Env', 'u_Mask', 'u_Normal2'];
const UNIT_INSTANCES = 9, UNIT_BAKED = 10, UNIT_GRADE = 11;

// One camera's worth of drawing: the world, or the miniature.
interface Space { clip: mat4; planes: Float32Array; eye: vec3; fog: Fog; room: boolean }

export interface SeeThrough { distance: number; draw: () => void }

export class MapScene {
    public drawnBatches = 0;
    public drawnTriangles = 0;
    public drawCalls = 0;
    public missingObjects = 0;      // props whose model could not be loaded

    private vao: WebGLVertexArrayObject;
    private owned: { buffers: WebGLBuffer[]; textures: WebGLTexture[]; arrays: WebGLVertexArrayObject[] } = { buffers: [], textures: [], arrays: [] };
    private light: WebGLTexture;
    private windows: number[] = [];
    private solid: number[] = [];
    private clear: number[] = [];
    private decals: number[] = [];
    private batches: Batch[];
    private seen: Uint8Array;
    private seenCluster = -3;
    private roomRow: Uint8Array | null = null;
    private skyVao: WebGLVertexArrayObject | null = null;
    private skyFaces: (Texture | null)[] = [];
    private worldFog: WorldFog;
    private roomFog: Fog;
    private counts: Int32Array;
    private offsets: Int32Array;
    private animated: Material[] = [];
    private started = new Set<Program>();
    private coverage: boolean;
    private space: Space = null!;
    private seconds = 0;
    private bound: Material | null = null;
    private boundPass = '';
    private exposure: Exposure | null = null;
    public grade: Grade | null = null;
    public destroyed = false;
    public propsReady = false;      // or found to be none
    // What else is drawn with the map (props.ts); set once their models are loaded.
    public props: PropLayer | null = null;

    constructor(private gpu: Gpu, bsp: BspFile, public readonly vis: Visibility, private mesh: WorldMesh, decals: DecalMesh,
        private materials: Map<string, Material>, private envs: Environment) {
        const gl = gpu.gl;
        this.coverage = gl.getParameter(gl.SAMPLES) > 1;
        this.vao = gl.createVertexArray()!;
        this.owned.arrays.push(this.vao);
        gl.bindVertexArray(this.vao);
        this.batches = [...mesh.batches, ...decals.batches];
        this.owned.buffers.push(gpu.buffer(gl.ARRAY_BUFFER, mesh.vertices.byteLength + decals.vertices.byteLength));
        gl.bufferSubData(gl.ARRAY_BUFFER, 0, mesh.vertices);
        gl.bufferSubData(gl.ARRAY_BUFFER, mesh.vertices.byteLength, decals.vertices);
        const attribute = (i: number, n: number, type: number, normal: boolean, at: number) => {
            gl.enableVertexAttribArray(i);
            gl.vertexAttribPointer(i, n, type, normal, STRIDE, at);
        };
        attribute(0, 3, gl.FLOAT, false, 0);
        attribute(1, 2, gl.FLOAT, false, 12);
        attribute(2, 4, gl.FLOAT, false, 20);
        attribute(3, 4, gl.BYTE, true, 36);
        attribute(4, 4, gl.BYTE, true, 40);
        attribute(5, 4, gl.UNSIGNED_BYTE, true, 44);
        this.owned.buffers.push(gpu.buffer(gl.ELEMENT_ARRAY_BUFFER, mesh.indices.byteLength + decals.indices.byteLength));
        gl.bufferSubData(gl.ELEMENT_ARRAY_BUFFER, 0, mesh.indices);
        gl.bufferSubData(gl.ELEMENT_ARRAY_BUFFER, mesh.indices.byteLength, decals.indices);
        gl.bindVertexArray(null);

        this.light = gl.createTexture()!;
        this.owned.textures.push(this.light);
        gl.bindTexture(gl.TEXTURE_2D_ARRAY, this.light);
        gl.texStorage3D(gl.TEXTURE_2D_ARRAY, 1, gl.RGB9_E5, PAGE, mesh.light.height, mesh.light.layers.length);
        gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
        mesh.light.layers.forEach((l, i) => gl.texSubImage3D(gl.TEXTURE_2D_ARRAY, 0, 0, 0, i, PAGE, mesh.light.height, 1, gl.RGB, gl.UNSIGNED_INT_5_9_9_9_REV, l));
        for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]])
            gl.texParameteri(gl.TEXTURE_2D_ARRAY, k, v);

        this.batches.forEach((b, i) => {
            if (b.material === '') { this.windows.push(i); return; }
            const m = materials.get(b.material)!;
            if (m.pass === 'none') return;
            if (i >= mesh.batches.length) { this.decals.push(i); return; }
            (this.passOf(b, m) === 'solid' || m.pass === 'cutout' ? this.solid : this.clear).push(i);
        });
        // Fewest changes of shader and material; cut-out surfaces last, they cost the most.
        const rank = (i: number) => { const m = materials.get(this.batches[i].material)!; return (m.pass === 'cutout' ? 1 << 20 : 0) + m.features * 4 + (m.twoSided ? 2 : 0); };
        this.solid.sort((a, b) => rank(a) - rank(b) || a - b);
        this.seen = new Uint8Array(this.batches.length);
        this.counts = new Int32Array(this.batches.length + 1);
        this.offsets = new Int32Array(this.batches.length + 1);
        this.animated = [...materials.values()].filter((m) => m.animate !== null);

        this.worldFog = new WorldFog(bsp);
        this.roomFog = fogOf(bsp.entities.find((e) => e.classname === 'sky_camera'), mesh.room?.scale ?? 1);
        if (bsp.hdr && mesh.lit) {
            // A map may set the range its brightness is kept in when it starts.
            const limit = (input: string, otherwise: number) => {
                const n = parseFloat(bsp.start.filter((a) => a.input === input).pop()?.parameter ?? '');
                return n >= 0 && n < 100 ? n : otherwise;
            };
            const hi = Math.max(0.05, Math.min(limit('setautoexposuremax', 2.3), 4.5));
            this.exposure = new Exposure(gl, Math.min(hi, limit('setautoexposuremin', 0.6)), hi);
        }
        if (mesh.room !== null) {
            const o = mesh.room.origin, row = vis.seenFrom(vis.clusterAt(o[0], o[1], o[2]));
            this.roomRow = row && row.slice();
        }
    }

    public setSky(faces: (Texture | null)[]): void {
        const gl = this.gpu.gl;
        if (faces.every((f) => f === null)) return;
        // rt +X, lf -X, bk +Y, ft -Y, up +Z, dn -Z, each with its picture's right and down.
        const axes = [
            [[1, 0, 0], [0, -1, 0], [0, 0, -1]], [[-1, 0, 0], [0, 1, 0], [0, 0, -1]],
            [[0, 1, 0], [1, 0, 0], [0, 0, -1]], [[0, -1, 0], [-1, 0, 0], [0, 0, -1]],
            [[0, 0, 1], [0, -1, 0], [1, 0, 0]], [[0, 0, -1], [0, -1, 0], [-1, 0, 0]],
        ];
        const v: number[] = [];
        axes.forEach(([n, r, d], i) => {
            const f = faces[i];
            // Sides twice as wide as high hold only the upper half.
            const tall = f !== null && i < 4 && f.width === f.height * 2 ? 2 : 1;
            const inset = f === null ? 0 : 0.5 / f.width;
            for (const [s, t] of [[0, 0], [1, 0], [1, 1], [0, 0], [1, 1], [0, 1]])
                v.push(...[0, 1, 2].map((k) => (n[k] + r[k] * (2 * s - 1) + d[k] * (2 * t - 1)) * 16),
                    s === 0 ? inset : 1 - inset, t * tall === 0 ? inset : t * tall - inset);
        });
        this.skyVao = gl.createVertexArray()!;
        this.owned.arrays.push(this.skyVao);
        gl.bindVertexArray(this.skyVao);
        this.owned.buffers.push(this.gpu.buffer(gl.ARRAY_BUFFER, new Float32Array(v)));
        gl.enableVertexAttribArray(0);
        gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 20, 0);
        gl.enableVertexAttribArray(1);
        gl.vertexAttribPointer(1, 2, gl.FLOAT, false, 20, 12);
        gl.bindVertexArray(null);
        this.skyFaces = faces;
    }

    private passOf(b: { blended: boolean }, m: Material): Pass { return b.blended && (m.pass === 'solid' || m.pass === 'cutout') ? 'blend' : m.pass; }

    public render(v: FrameView): void {
        const gl = this.gpu.gl, cam = v.camera;
        this.drawnBatches = this.drawnTriangles = this.drawCalls = 0;
        this.seconds = v.seconds;
        this.started.clear();
        this.bound = null;
        for (const m of this.animated) m.animate!(v.seconds, m);

        const cluster = this.vis.clusterAt(cam.eye[0], cam.eye[1], cam.eye[2]);
        const row = this.vis.seenFrom(cluster);
        if (cluster !== this.seenCluster) {
            this.seenCluster = cluster;
            this.batches.forEach((b, i) => {
                this.seen[i] = b.room || b.clusters === null || row === null || b.clusters.some((c) => sees(row, c)) ? 1 : 0;
            });
        }

        gl.enable(gl.DEPTH_TEST);
        gl.depthFunc(gl.LEQUAL);
        gl.depthMask(true);
        gl.colorMask(true, true, true, true);
        gl.enable(gl.CULL_FACE);
        gl.frontFace(gl.CW);
        gl.disable(gl.BLEND);
        gl.clearColor(0, 0, 0, 1);
        gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);

        this.grade?.bind(UNIT_GRADE, cam.eye);
        const world: Space = { clip: cam.clip, planes: cam.planes, eye: cam.eye, fog: this.worldFog.at(cam.eye), room: false };
        const windows = this.windows.filter((i) => this.visible(i, world));
        this.drawSky(v);
        // Outside the map there is no window to look through; show the sky all the same.
        if (windows.length > 0 || row === null) {
            if (this.mesh.room !== null && (row === null || windows.some((i) => !this.batches[i].flatSky))) {
                const eye = vec3.scaleAndAdd(vec3.create(), this.mesh.room.origin, cam.eye, 1 / this.mesh.room.scale);
                const clip = mat4.create(), planes = new Float32Array(20);
                clipFrom(clip, cam, eye, v.fovY, v.aspect, Math.max(0.1, NEAR / this.mesh.room.scale));
                planesOf(planes, clip);
                this.drawSpace({ clip, planes, eye, fog: this.roomFog, room: true }, this.roomRow);
                gl.depthMask(true);
                gl.clear(gl.DEPTH_BUFFER_BIT);
            }
        }
        this.space = world;
        if (windows.length > 0) {
            const p = this.gpu.program('window', WORLD_VERTEX, DEPTH_FRAGMENT, [], WORLD_ATTRIBUTES);
            gl.useProgram(p.handle);
            gl.uniformMatrix4fv(p.at.u_Clip, false, world.clip);
            gl.colorMask(false, false, false, false);
            gl.bindVertexArray(this.vao);       // one-sided: from outside the map they hide nothing
            this.drawBatches(windows, 0, windows.length);
            gl.colorMask(true, true, true, true);
        }
        this.drawSpace(world, row);
        gl.depthMask(true);
        gl.bindVertexArray(null);
        this.exposure?.measure();
    }

    public get brightness(): number { return this.exposure?.value ?? 1; }

    private visible(i: number, s: Space): boolean {
        const b = this.batches[i];
        return b.room === s.room && this.seen[i] !== 0 && boxInside(s.planes, b.lo, b.hi);
    }

    private drawSky(v: FrameView): void {
        if (this.skyVao === null) return;
        const gl = this.gpu.gl;
        const p = this.gpu.program('sky', SKY_VERTEX, SKY_FRAGMENT, this.grade ? ['GRADE'] : [], ['a_Pos', 'a_UV']);
        const clip = mat4.create();
        clipFrom(clip, v.camera, vec3.create(), v.fovY, v.aspect, 1);
        gl.useProgram(p.handle);
        gl.uniformMatrix4fv(p.at.u_Clip, false, clip);
        gl.uniform1i(p.at.u_Base, 0);
        gl.uniform1i(p.at.u_Grade, UNIT_GRADE);
        gl.uniform1f(p.at.u_Exposure, this.exposure?.value ?? 1);
        gl.activeTexture(gl.TEXTURE0);
        gl.disable(gl.DEPTH_TEST);
        gl.disable(gl.CULL_FACE);
        gl.bindVertexArray(this.skyVao);
        this.skyFaces.forEach((f, i) => {
            if (f === null) return;
            gl.bindTexture(gl.TEXTURE_2D, f.handle);
            gl.drawArrays(gl.TRIANGLES, i * 6, 6);
        });
        gl.enable(gl.DEPTH_TEST);
        gl.enable(gl.CULL_FACE);
        this.bound = null;
    }

    private drawSpace(s: Space, row: Uint8Array | null): void {
        const gl = this.gpu.gl;
        this.space = s;
        this.started.clear();
        this.bound = null;
        const list = this.solid.filter((i) => this.visible(i, s));
        gl.bindVertexArray(this.vao);
        for (let i = 0; i < list.length;) {
            const b = this.batches[list[i]], m = this.materials.get(b.material)!;
            let end = i + 1;
            while (end < list.length && this.batches[list[end]].material === b.material) end++;
            this.use(m, m.pass, false, b);
            this.drawBatches(list, i, end);
            i = end;
        }
        this.drawDecals(s);
        const behind: SeeThrough[] = [];
        this.props?.collect(this, s.planes, s.eye, row, s.room, behind);

        for (const i of this.clear) {
            if (!this.visible(i, s)) continue;
            const b = this.batches[i], m = this.materials.get(b.material)!;
            const d = vec3.create();
            for (let k = 0; k < 3; k++) d[k] = Math.max(b.lo[k] - s.eye[k], 0, s.eye[k] - b.hi[k]);
            const mid = Math.hypot(...[0, 1, 2].map((k) => (b.lo[k] + b.hi[k]) / 2 - s.eye[k]));
            behind.push({ distance: (vec3.length(d) + mid) / 2, draw: () => {
                gl.bindVertexArray(this.vao);
                this.use(m, this.passOf(b, m), false, b);
                this.one[0] = i;
                this.drawBatches(this.one, 0, 1);
            } });
        }
        behind.sort((a, b) => b.distance - a.distance);
        gl.depthMask(false);
        for (const x of behind) x.draw();
        gl.disable(gl.BLEND);
        gl.disable(gl.SAMPLE_ALPHA_TO_COVERAGE);
        gl.enable(gl.CULL_FACE);
        gl.depthMask(true);
        this.bound = null;
    }
    private one = [0];

    // In the order the map gives them, since they may lie on one another.
    private drawDecals(s: Space): void {
        const gl = this.gpu.gl;
        const list = this.decals.filter((i) => this.visible(i, s));
        if (list.length === 0) return;
        gl.enable(gl.POLYGON_OFFSET_FILL);
        gl.polygonOffset(-1, -2);
        gl.depthMask(false);
        for (let i = 0; i < list.length;) {
            const b = this.batches[list[i]], m = this.materials.get(b.material)!;
            let end = i + 1;
            while (end < list.length && this.batches[list[end]].material === b.material) end++;
            this.use(m, m.pass, false, b);
            this.drawBatches(list, i, end);
            i = end;
        }
        gl.depthMask(true);
        gl.disable(gl.POLYGON_OFFSET_FILL);
    }

    // Batches of one material: neighbours in the index buffer become one range, and the
    // ranges one call where the browser can.
    private drawBatches(list: number[], from: number, to: number): void {
        const gl = this.gpu.gl, all = this.batches;
        let n = 0;
        for (let i = from; i < to; i++) {
            const b = all[list[i]];
            this.drawnBatches++;
            this.drawnTriangles += b.count / 3;
            if (n > 0 && this.offsets[n - 1] + this.counts[n - 1] * 4 === b.first * 4) this.counts[n - 1] += b.count;
            else { this.offsets[n] = b.first * 4; this.counts[n++] = b.count; }
        }
        if (this.gpu.multiDraw && n > 1) {
            this.drawCalls++;
            this.gpu.multiDraw.multiDrawElementsWEBGL(gl.TRIANGLES, this.counts, 0, gl.UNSIGNED_INT, this.offsets, 0, n);
        } else for (let i = 0; i < n; i++) {
            this.drawCalls++;
            gl.drawElements(gl.TRIANGLES, this.counts[i], gl.UNSIGNED_INT, this.offsets[i]);
        }
    }

    // Everything a draw with this material needs, skipping what is already set.
    public use(m: Material, pass: Pass, prop: boolean, at: { lo: vec3; hi: vec3 }): Program {
        const gl = this.gpu.gl;
        const key = `${pass}${prop ? 'p' : 'w'}`;
        const defines: string[] = [];
        const liquid = pass === 'water' || pass === 'refract';
        if (liquid) { if (pass === 'water') defines.push('WATER'); }
        else {
            if (m.features & Feature.Bump && !prop) defines.push('BUMP');
            if (m.features & Feature.Second) defines.push('SECOND');
            if (m.features & Feature.Seamless) defines.push('SEAMLESS');
            if (m.textures[Slot.BlendMap]) defines.push('BLEND_MAP');
            if (m.textures[Slot.Normal2] && m.features & Feature.Bump) defines.push('NORMAL2');
            if (m.features & Feature.Detail && m.textures[Slot.Detail]) defines.push('DETAIL');
            if (m.features & Feature.Env) defines.push('ENV');
            if (pass === 'cutout') { defines.push('CUTOUT'); if (this.coverage) defines.push('COVERAGE'); }
            if (pass === 'modulate') defines.push('MODULATE');
            if (pass === 'add') defines.push('ADD');
            if (m.twoSided) defines.push('TWO_SIDED');
        }
        if (this.grade !== null) defines.push('GRADE');
        const program = this.gpu.program(`${prop ? 'prop' : 'world'}${liquid ? ' liquid' : ''}`, prop ? PROP_VERTEX : WORLD_VERTEX,
            liquid ? LIQUID_FRAGMENT : SURFACE_FRAGMENT, defines, prop ? PROP_ATTRIBUTES : WORLD_ATTRIBUTES);
        if (this.bound === m && this.boundPass === key && !m.nearestEnv) return program;
        gl.useProgram(program.handle);
        if (!this.started.has(program)) {
            this.started.add(program);
            SLOTS.forEach((s, i) => gl.uniform1i(program.at[s], i));
            gl.uniform1i(program.at.u_Instances, UNIT_INSTANCES);
            gl.uniform1i(program.at.u_BakedLight, UNIT_BAKED);
            gl.uniform1i(program.at.u_Grade, UNIT_GRADE);
            gl.uniformMatrix4fv(program.at.u_Clip, false, this.space.clip);
            const e = this.space.eye;
            gl.uniform4f(program.at.u_Eye, e[0], e[1], e[2], this.exposure?.value ?? 1);
            gl.uniform4fv(program.at.u_FogColor, this.space.fog.color);
            gl.uniform4fv(program.at.u_Fog, this.space.fog.range);
            gl.uniform1f(program.at.u_Time, this.seconds);
        }
        gl.uniform4fv(program.at.P, m.p);
        const bind = (slot: Slot, target: number, t: WebGLTexture) => { gl.activeTexture(gl.TEXTURE0 + slot); gl.bindTexture(target, t); };
        bind(Slot.Base, gl.TEXTURE_2D, m.textures[Slot.Base]?.handle ?? this.gpu.white);
        bind(Slot.Light, gl.TEXTURE_2D_ARRAY, this.light);
        if (m.features & Feature.Bump || liquid) bind(Slot.Normal, gl.TEXTURE_2D, m.textures[Slot.Normal]?.handle ?? this.gpu.flat);
        if (m.features & Feature.Second) bind(Slot.Base2, gl.TEXTURE_2D, m.textures[Slot.Base2]?.handle ?? this.gpu.white);
        for (const s of [Slot.BlendMap, Slot.Detail, Slot.Mask, Slot.Normal2]) if (m.textures[s]) bind(s, gl.TEXTURE_2D, m.textures[s]!.handle);
        if (m.features & Feature.Env || liquid) {
            const own = m.textures[Slot.Env] ?? this.envs.nearest([(at.lo[0] + at.hi[0]) / 2, (at.lo[1] + at.hi[1]) / 2, (at.lo[2] + at.hi[2]) / 2]);
            bind(Slot.Env, gl.TEXTURE_CUBE_MAP, own?.handle ?? this.gpu.blackCube);
            if (liquid) gl.uniform4f(program.at.u_Mirror, ...this.envs.sky, own ? 0 : 1);
        }
        const state = (cap: number, on: boolean) => (on ? gl.enable(cap) : gl.disable(cap));
        state(gl.CULL_FACE, !m.twoSided);
        state(gl.SAMPLE_ALPHA_TO_COVERAGE, pass === 'cutout' && this.coverage);
        state(gl.BLEND, pass !== 'solid' && pass !== 'cutout');
        if (pass === 'add') gl.blendFunc(gl.ONE, gl.ONE);
        else if (pass === 'modulate') gl.blendFunc(gl.DST_COLOR, gl.SRC_COLOR);
        else if (pass === 'refract') {
            gl.blendColor(Math.min(1, m.p[24]), Math.min(1, m.p[25]), Math.min(1, m.p[26]), 1);     // what lies behind is dyed by the glass
            gl.blendFunc(gl.ONE, gl.CONSTANT_COLOR);
        }
        else gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
        this.bound = m;
        this.boundPass = key;
        return program;
    }

    public destroy(): void {
        const gl = this.gpu.gl;
        this.destroyed = true;
        this.props?.destroy();
        this.props = null;
        this.exposure?.destroy();
        this.grade?.destroy();
        for (const b of this.owned.buffers) gl.deleteBuffer(b);
        for (const t of this.owned.textures) gl.deleteTexture(t);
        for (const a of this.owned.arrays) gl.deleteVertexArray(a);
        this.envs.destroy();
    }
}

export interface PropLayer {
    collect(scene: MapScene, planes: Float32Array, eye: vec3, row: Uint8Array | null, room: boolean, behind: SeeThrough[]): void;
    destroy(): void;
}

// The map's cube maps, and what its sky looks like from a distance.
export interface Environment {
    sky: [number, number, number];
    nearest(at: ArrayLike<number>): Texture | null;
    destroy(): void;
}
