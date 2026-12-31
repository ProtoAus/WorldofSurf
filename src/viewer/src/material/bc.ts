// S3TC (BC1 to BC3) in software, for the devices whose graphics chip lacks it: most
// phones. From the published layout of the blocks (OpenGL's EXT_texture_compression_s3tc).
import { Bytes } from '../bytes.js';
import { blockBytes, Packing } from './vtf.js';

export function decodeBlocks(src: Bytes, packing: Packing, w: number, h: number): Bytes {
    const out = new Uint8Array(w * h * 4), size = blockBytes(packing);
    const colour = new Uint8Array(16), alpha = new Uint8Array(8);
    let p = 0;
    for (let by = 0; by < h; by += 4)
        for (let bx = 0; bx < w; bx += 4, p += size) {
            const c = p + size - 8;
            const c0 = src[c] | src[c + 1] << 8, c1 = src[c + 2] | src[c + 3] << 8;
            const four = c0 > c1 || packing !== 'bc1';
            for (let k = 0; k < 2; k++) {
                const v = k === 0 ? c0 : c1;
                colour[k * 4] = (v >> 11) * 255 / 31; colour[k * 4 + 1] = (v >> 5 & 63) * 255 / 63; colour[k * 4 + 2] = (v & 31) * 255 / 31;
                colour[k * 4 + 3] = 255;
            }
            for (let k = 0; k < 3; k++) {
                const a = colour[k], b = colour[4 + k];
                colour[8 + k] = four ? (2 * a + b) / 3 : (a + b) / 2;
                colour[12 + k] = four ? (a + 2 * b) / 3 : 0;
            }
            colour[11] = 255; colour[15] = four ? 255 : 0;
            if (packing === 'bc3') {
                const a0 = alpha[0] = src[p], a1 = alpha[1] = src[p + 1];
                const n = a0 > a1 ? 7 : 5;
                for (let k = 1; k < n; k++) alpha[k + 1] = ((n - k) * a0 + k * a1) / n;
                if (n === 5) { alpha[6] = 0; alpha[7] = 255; }
            }
            for (let y = 0; y < 4 && by + y < h; y++)
                for (let x = 0; x < 4 && bx + x < w; x++) {
                    const i = y * 4 + x, q = ((by + y) * w + bx + x) * 4;
                    const k = (src[c + 4 + y] >> (2 * x) & 3) * 4;
                    out[q] = colour[k]; out[q + 1] = colour[k + 1]; out[q + 2] = colour[k + 2]; out[q + 3] = colour[k + 3];
                    if (packing === 'bc2') out[q + 3] = (src[p + (i >> 1)] >> (4 * (i & 1)) & 15) * 17;
                    else if (packing === 'bc3') {
                        const bit = 3 * i, at = p + 2 + (bit >> 3);
                        out[q + 3] = alpha[(src[at] | (at + 1 < p + 8 ? src[at + 1] : 0) << 8) >> (bit & 7) & 7];
                    }
                }
        }
    return out;
}
