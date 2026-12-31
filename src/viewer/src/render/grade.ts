// Colour correction: tables a map recolours its picture with (32 steps each of red, green
// and blue, red fastest), weighted by where the camera is and mixed into one.
import { vec3 } from 'gl-matrix';
import { BspFile } from '../bsp/bsp.js';
import { Bytes } from '../bytes.js';
import { GL } from './gl.js';

const N = 32, BYTES = N * N * N * 3, MAX_TABLES = 8;

interface Table { at: vec3; near: number; far: number; weight: number; colours: Bytes }

export async function loadGrades(bsp: BspFile, read: (path: string) => Promise<Bytes | null>): Promise<Table[]> {
    const out = await Promise.all(bsp.entities.filter((e) => e.classname === 'color_correction' && !e.hidden).slice(0, MAX_TABLES).map(async (e) => {
        const weight = Math.max(0, Math.min(1, e.number('maxweight', 1)));
        const file = e.get('filename').toLowerCase().replace(/\\/g, '/');
        const colours = weight > 0 && file.endsWith('.raw') ? await read(file).catch(() => null) : null;
        return colours === null || colours.length < BYTES ? null
            : { at: e.vector('origin') ?? vec3.create(), near: e.number('minfalloff', 0), far: e.number('maxfalloff', 200), weight, colours };
    }));
    return out.filter((t) => t !== null);
}

export class Grade {
    public readonly texture: WebGLTexture;
    private last = '';
    private mixed = new Uint8Array(N * N * N * 4).fill(255);

    constructor(private gl: GL, private tables: Table[]) {
        this.texture = gl.createTexture()!;
        gl.bindTexture(gl.TEXTURE_3D, this.texture);
        gl.texStorage3D(gl.TEXTURE_3D, 1, gl.RGBA8, N, N, N);
        for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
            [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_R, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_3D, k, v);
    }

    public bind(unit: number, eye: vec3): void {
        const gl = this.gl;
        gl.activeTexture(gl.TEXTURE0 + unit);
        gl.bindTexture(gl.TEXTURE_3D, this.texture);
        // Distances below 0 mean everywhere. In steps, so walking does not refill it each frame.
        const w = this.tables.map((t) => t.near < 0 || t.far < 0 ? t.weight
            : Math.round(32 * t.weight * Math.max(0, Math.min(1, (t.far - vec3.distance(eye, t.at)) / Math.max(1, t.far - t.near)))) / 32);
        const key = w.join();
        if (key === this.last) return;
        this.last = key;
        const sum = w.reduce((a, b) => a + b, 0), share = w.map((x) => x / Math.max(1, sum)), own = Math.max(0, 1 - sum);
        for (let i = 0; i < N * N * N; i++) for (let k = 0; k < 3; k++) {
            let c = own * ((i >> (5 * k)) & 31) * 255 / 31;
            for (let t = 0; t < share.length; t++) c += share[t] * this.tables[t].colours[i * 3 + k];
            this.mixed[i * 4 + k] = c + 0.5;
        }
        gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
        gl.texSubImage3D(gl.TEXTURE_3D, 0, 0, 0, 0, N, N, N, gl.RGBA, gl.UNSIGNED_BYTE, this.mixed);
    }

    public destroy(): void { this.gl.deleteTexture(this.texture); }
}
