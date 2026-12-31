// Light for props the map stores none for: the ambient samples of the leaf they stand in,
// and the map's lamps that reach them, as one colour for each of the six directions.
import { BspFile, Lump } from '../bsp/bsp.js';
import { Visibility } from '../bsp/visibility.js';
import { Outlook } from '../bsp/world.js';
import { viewOf } from '../bytes.js';

export type LightCube = Float32Array;       // +x -x +y -y +z -z, rgb each

interface Lamp { at: number[]; color: number[]; dir: number[]; cluster: number; kind: number; inner: number; outer: number; radius: number; falloff: number[] }
const SURFACE = 0, POINT = 1, SPOT = 2, SUN = 3;
const MAX_LAMPS = 8192;
const UNLIT = [1.2, 0.8, 1, 0.6, 1.5, 0.5];     // by direction, as LightCube

export class PropLight {
    private lamps: Lamp[] = [];
    private samples: DataView;
    private index: DataView;
    private leaves: DataView;
    private leafSize: number;
    private skyLeaf = new Map<number, number[][]>();        // leaf -> planes of its sky faces

    constructor(private bsp: BspFile, private vis: Visibility, private looks: Outlook) {
        this.samples = viewOf(bsp.lump(Lump.Ambient));
        this.index = viewOf(bsp.lump(Lump.AmbientIndex));
        this.leaves = viewOf(bsp.lump(Lump.Leaves));
        this.leafSize = bsp.lumpVersion(Lump.Leaves) === 1 ? 32 : 56;
        const v = viewOf(bsp.lump(Lump.WorldLights)), size = bsp.lumpVersion(Lump.WorldLights) > 0 ? 100 : 88;
        const three = (p: number) => [0, 4, 8].map((k) => v.getFloat32(p + k, true));
        for (let p = 0; p + size <= v.byteLength && this.lamps.length < MAX_LAMPS; p += size) {
            const q = p + size - 88;        // the longer record has one more vector after the direction
            const f = (k: number) => v.getFloat32(q + k, true);
            const kind = v.getInt32(q + 40, true);
            const l: Lamp = { at: three(p), color: three(p + 12), dir: three(p + 24), cluster: v.getInt32(q + 36, true),
                kind, inner: f(48), outer: f(52), radius: f(60), falloff: [f(64), f(68), f(72)] };
            if ([SURFACE, POINT, SPOT, SUN].includes(kind) && [...l.at, ...l.color, ...l.dir].every(Number.isFinite)
                && l.color.some((c) => c > 0)) this.lamps.push(l);
        }
    }

    public at(x: number, y: number, z: number): LightCube {
        const cube = new Float32Array(18), p = [x, y, z];
        let leaf = this.vis.leafAt(x, y, z);
        // A prop's middle often lies in the ground it stands on.
        for (const up of [16, 48, 96, -16, -48]) {
            if (!this.vis.solid(leaf)) break;
            const l = this.vis.leafAt(x, y, z + up);
            if (!this.vis.solid(l)) { leaf = l; p[2] = z + up; }
        }
        if (!this.ambient(leaf, p, cube)) {
            // Half of what the walls around it have; without any, enough to see its shape.
            const g = this.looks.glow(leaf)?.map((c) => Math.min(c, 4) * 0.5) ?? [0.18, 0.18, 0.18];
            for (let i = 0; i < 18; i++) cube[i] = g[i % 3] * UNLIT[(i / 3) | 0];
        }
        this.direct(p, cube);
        return cube;
    }

    private ambient(leaf: number, p: number[], cube: LightCube): boolean {
        if (this.samples.byteLength === 0 || this.index.byteLength === 0) return false;
        const leafs = this.vis.leafCluster.length;
        const wide = this.index.byteLength === 8 * leafs, at = leaf * (wide ? 8 : 4);
        if (at + (wide ? 8 : 4) > this.index.byteLength) return false;
        const count = wide ? this.index.getUint32(at, true) : this.index.getUint16(at, true);
        const first = wide ? this.index.getUint32(at + 4, true) : this.index.getUint16(at + 2, true);
        if (count === 0 || count > 65536 || (first + count) * 28 > this.samples.byteLength) return false;
        const q = leaf * this.leafSize, floats = this.bsp.lumpVersion(Lump.Leaves) === 2;
        const lo = [0, 1, 2].map((k) => floats ? this.leaves.getFloat32(q + 12 + 4 * k, true) : this.leaves.getInt16(q + 8 + 2 * k, true));
        const hi = [0, 1, 2].map((k) => floats ? this.leaves.getFloat32(q + 24 + 4 * k, true) : this.leaves.getInt16(q + 14 + 2 * k, true));
        let weight = 0;
        for (let i = 0; i < count; i++) {
            const s = (first + i) * 28;
            let d = 64;
            for (let k = 0; k < 3; k++) d += (lo[k] + (hi[k] - lo[k]) * this.samples.getUint8(s + 24 + k) / 255 - p[k]) ** 2;
            const w = 1 / d;
            weight += w;
            for (let f = 0; f < 6; f++) {
                const e = 2 ** this.samples.getInt8(s + f * 4 + 3) * w;
                for (let c = 0; c < 3; c++) cube[f * 3 + c] += this.samples.getUint8(s + f * 4 + c) * e;
            }
        }
        for (let i = 0; i < 18; i++) cube[i] /= weight;
        return true;
    }

    private direct(p: number[], cube: LightCube): void {
        const row = this.vis.seenFrom(this.vis.clusterAt(p[0], p[1], p[2]));
        for (const l of this.lamps) {
            const to = [0, 1, 2].map((k) => (l.kind === SUN ? -l.dir[k] : l.at[k] - p[k]));
            const d = Math.hypot(...to);
            if (d === 0) continue;
            for (let k = 0; k < 3; k++) to[k] /= d;
            let strength = 1;
            if (l.kind !== SUN) {
                if (row !== null && l.cluster >= 0 && (row[l.cluster >> 3] & (1 << (l.cluster & 7))) === 0) continue;
                if (l.radius > 0 && d > l.radius) continue;
                const f = l.kind === SURFACE ? d * d : l.falloff[0] + l.falloff[1] * d + l.falloff[2] * d * d;
                if (!(f > 0)) continue;
                strength = 1 / f;
                const along = -(to[0] * l.dir[0] + to[1] * l.dir[1] + to[2] * l.dir[2]);
                if (l.kind !== POINT && along <= 0) continue;
                if (l.kind === SURFACE) strength *= along;
                if (l.kind === SPOT) {
                    if (along <= l.outer) continue;
                    strength *= along * (along >= l.inner || l.inner <= l.outer ? 1 : (along - l.outer) / (l.inner - l.outer));
                }
            }
            if (Math.max(...l.color) * strength < 0.004) continue;
            if (l.kind === SUN ? !this.sunlit(p, to) : !this.vis.clear(p, l.at.map((x, k) => x - to[k] * 2))) continue;
            for (let k = 0; k < 3; k++) {
                const face = k * 2 + (to[k] >= 0 ? 0 : 1);
                for (let c = 0; c < 3; c++) cube[face * 3 + c] += l.color[c] * strength * Math.abs(to[k]);
            }
        }
    }

    // Whether the first thing towards the sun is the sky.
    private sunlit(p: number[], to: number[]): boolean {
        const step = this.vis.firstSolid(p, to.map((x, k) => p[k] + x * 65536));
        if (step === null) return true;
        let sky = this.skyLeaf.get(step.leaf);
        if (sky === undefined) this.skyLeaf.set(step.leaf, sky = this.looks.sky(step.leaf));
        return sky.some((n) => Math.abs(step.at[0] * n[0] + step.at[1] * n[1] + step.at[2] * n[2] - n[3]) < 2);
    }
}
