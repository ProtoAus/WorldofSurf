// The map's baked light in one texture array. Luxels keep their own size and lie edge
// to edge: Source stores one sample more than a face has luxels, and a face only reads
// between the centres of its first and last, so no neighbour can bleed in.
import { Bytes } from '../bytes.js';

export const PAGE = 2048;
const MAX_PAGES = 16;               // 256 MB

export interface LightRequest {
    offset: number;                 // of the first style's samples in the lump
    w: number; h: number;           // samples
    directional: boolean;           // three more pages follow, one per bump direction
}

// Where a request's light went: samples `w`x`h` at (x, y) of `layer`; `step` texels to the
// right the next directional page, 0 without.
export interface LightPatch { x: number; y: number; layer: number; w: number; h: number; step: number }

export interface LightAtlas {
    layers: Uint32Array<ArrayBuffer>[];     // PAGE wide, `height` high, RGB9E5
    height: number;
    patches: (LightPatch | null)[];
}

// Very large bakes are thinned by whole steps; the first and last sample of a face stay.
const thinned = (samples: number, stride: number) => Math.ceil((samples - 1) / stride) + 1;

function plan(requests: LightRequest[], order: number[], stride: number, directional: boolean): { patches: (LightPatch | null)[]; layers: number; height: number } | null {
    const patches: (LightPatch | null)[] = new Array(requests.length).fill(null);
    let x = 0, y = 0, row = 0, layer = 0;
    for (const i of order) {
        const r = requests[i];
        const w = thinned(r.w, stride), h = thinned(r.h, stride);
        if (w > PAGE || h > PAGE) continue;
        const dir = directional && r.directional && w * 4 <= PAGE;
        const span = dir ? w * 4 : w;
        if (x + span > PAGE) { x = 0; y += row; row = 0; }
        if (y + h > PAGE) { x = 0; y = 0; row = 0; if (++layer >= MAX_PAGES) return null; }
        patches[i] = { x, y, layer, w, h, step: dir ? w : 0 };
        x += span;
        row = Math.max(row, h);
    }
    return { patches, layers: layer + 1, height: layer > 0 ? PAGE : Math.max(1, y + row) };
}

// A sample is three bytes and a shared signed exponent, r * 2^e / 255 of full brightness.
// RGB9E5 is the same idea with nine bits: twice the byte, and an exponent 15 higher, gives
// r * 2^e / 256, which the shader scales by 256 / 255.
const EXPONENT = new Int32Array(256), DROP = new Uint8Array(256);
for (let e = 0; e < 256; e++) {
    const biased = (e < 128 ? e : e - 256) + 15;
    EXPONENT[e] = Math.max(0, Math.min(31, biased)) << 27;
    DROP[e] = biased < 0 ? Math.min(9, -biased) : biased > 31 ? 255 : 0;
}

export function buildLightmaps(light: Bytes, requests: LightRequest[]): LightAtlas {
    const usable = requests.map((r) => r.offset >= 0 && r.w > 0 && r.h > 0 && r.w <= 4096 && r.h <= 4096
        && r.offset + r.w * r.h * 4 * (r.directional ? 4 : 1) <= light.length);
    const order = requests.map((_, i) => i).filter((i) => usable[i])
        .sort((a, b) => requests[b].h - requests[a].h || requests[b].w - requests[a].w);
    let stride = 1, directional = true;
    let p = plan(requests, order, stride, directional);
    if (p === null) { directional = false; p = plan(requests, order, stride, directional); }
    while (p === null && stride < 64) { stride *= 2; p = plan(requests, order, stride, directional); }
    if (p === null) return { layers: [new Uint32Array(PAGE)], height: 1, patches: requests.map(() => null) };

    const layers = Array.from({ length: p.layers }, () => new Uint32Array(PAGE * p.height));
    for (const i of order) {
        const r = requests[i], to = p.patches[i];
        if (to === null) continue;
        const out = layers[to.layer];
        for (let page = 0; page < (to.step > 0 ? 4 : 1); page++) {
            const base = r.offset + page * r.w * r.h * 4;
            for (let y = 0; y < to.h; y++) {
                const from = base + Math.min(r.h - 1, y * stride) * r.w * 4;
                let q = (to.y + y) * PAGE + to.x + page * to.w;
                for (let x = 0; x < to.w; x++) {
                    const s = from + (stride === 1 ? x : Math.min(r.w - 1, x * stride)) * 4;
                    const e = light[s + 3], drop = DROP[e];
                    out[q++] = drop === 0
                        ? light[s] << 1 | light[s + 1] << 10 | light[s + 2] << 19 | EXPONENT[e]
                        : drop === 255 ? 0x7ffffff | EXPONENT[e]
                        : (light[s] << 1 >> drop) | (light[s + 1] << 1 >> drop) << 9 | (light[s + 2] << 1 >> drop) << 18;
                }
            }
        }
    }
    return { layers, height: p.height, patches: p.patches };
}
