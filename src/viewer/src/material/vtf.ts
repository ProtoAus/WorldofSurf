// Valve's texture files: header, then the images smallest first, each level holding all
// frames, each frame all faces. Layouts as WOS-Next's src/material.rs reads them.
import { Bytes, need, part, viewOf } from '../bytes.js';

export const VTF_POINT = 0x1, VTF_CLAMP_S = 0x4, VTF_CLAMP_T = 0x8, VTF_ENVMAP = 0x4000;

// 'half' is linear light in 16-bit floats, brighter than a screen's white where it is.
export type Packing = 'rgba' | 'half' | 'bc1' | 'bc2' | 'bc3' | 'bc7';
export interface Image {
    width: number; height: number;
    packing: Packing;
    flags: number;
    // [frame or cube face][level], largest first.
    layers: Bytes[][];
}

const BC: Record<number, Packing> = { 13: 'bc1', 20: 'bc1', 14: 'bc2', 15: 'bc3', 70: 'bc7' };
const PIXEL: Record<number, number> = { 0: 4, 1: 4, 11: 4, 12: 4, 16: 4, 23: 4, 26: 4, 2: 3, 3: 3, 9: 3, 10: 3,
    4: 2, 6: 2, 17: 2, 18: 2, 19: 2, 21: 2, 22: 2, 5: 1, 8: 1, 24: 8, 25: 8 };

export const blockBytes = (p: Packing) => (p === 'bc1' ? 8 : 16);

export function levelBytes(format: number, w: number, h: number): number {
    const bc = BC[format];
    if (bc !== undefined) return ((w + 3) >> 2) * ((h + 3) >> 2) * blockBytes(bc);
    const size = PIXEL[format];
    need(size !== undefined, `texture format ${format}`);
    return w * h * size;
}

// Colour times 8 x alpha, the bytes HDR sky pictures are stored in, as 'half': one table
// by the product of the two bytes.
let products: Uint16Array | null = null;
function spreadLight(src: Bytes): Bytes {
    if (products === null) {
        products = new Uint16Array(255 * 255 + 1);
        for (let i = 1; i < products.length; i++) {
            const x = i * 8 / 65025, e = Math.max(-14, Math.floor(Math.log2(x)));
            products[i] = x < 2 ** -14 ? x * 2 ** 24 : ((e + 15) << 10) + (x / 2 ** e - 1) * 1024;
        }
    }
    const out = new Uint16Array(src.length);
    for (let p = 0; p < src.length; p += 4) {
        const a = src[p + 3];
        out[p] = products[src[p + 2] * a]; out[p + 1] = products[src[p + 1] * a]; out[p + 2] = products[src[p] * a]; out[p + 3] = 0x3c00;
    }
    return new Uint8Array(out.buffer);
}

// Everything else that is not block compressed becomes RGBA8.
function toRgba(src: Bytes, format: number): Bytes {
    if (format === 0) return src;
    const n = src.length / PIXEL[format], out = new Uint8Array(n * 4);
    const v = viewOf(src);
    const spread = (x: number, bits: number) => Math.round((x & ((1 << bits) - 1)) * 255 / ((1 << bits) - 1));
    for (let i = 0, q = 0; i < n; i++, q += 4) {
        const p = i * PIXEL[format];
        let r = 255, g = 255, b = 255, a = 255;
        switch (format) {
        case 1: a = src[p]; b = src[p + 1]; g = src[p + 2]; r = src[p + 3]; break;
        case 2: case 9: r = src[p]; g = src[p + 1]; b = src[p + 2]; if (format === 9 && r === 0 && g === 0 && b === 255) { b = 0; a = 0; } break;
        case 3: case 10: b = src[p]; g = src[p + 1]; r = src[p + 2]; if (format === 10 && r === 0 && g === 0 && b === 255) { b = 0; a = 0; } break;
        case 16: b = src[p]; g = src[p + 1]; r = src[p + 2]; break;
        case 5: r = g = b = src[p]; break;
        case 6: r = g = b = src[p]; a = src[p + 1]; break;
        case 8: a = src[p]; break;
        case 11: a = src[p]; r = src[p + 1]; g = src[p + 2]; b = src[p + 3]; break;
        case 12: b = src[p]; g = src[p + 1]; r = src[p + 2]; a = src[p + 3]; break;
        case 4: { const w = v.getUint16(p, true); r = spread(w, 5); g = spread(w >> 5, 6); b = spread(w >> 11, 5); break; }
        case 17: { const w = v.getUint16(p, true); b = spread(w, 5); g = spread(w >> 5, 6); r = spread(w >> 11, 5); break; }
        case 18: case 21: { const w = v.getUint16(p, true); b = spread(w, 5); g = spread(w >> 5, 5); r = spread(w >> 10, 5); if (format === 21) a = w >> 15 ? 255 : 0; break; }
        case 19: { const w = v.getUint16(p, true); b = spread(w, 4); g = spread(w >> 4, 4); r = spread(w >> 8, 4); a = spread(w >> 12, 4); break; }
        case 22: r = src[p] ^ 128; g = src[p + 1] ^ 128; break;
        case 25: r = src[p + 1]; g = src[p + 3]; b = src[p + 5]; a = src[p + 7]; break;
        default: r = src[p]; g = src[p + 1]; b = src[p + 2]; a = src[p + 3];
        }
        out[q] = r; out[q + 1] = g; out[q + 2] = b; out[q + 3] = a;
    }
    return out;
}

export interface VtfOptions {
    largest?: number;       // leave out levels bigger than this, when smaller ones follow
    scaled?: boolean;       // see spreadLight
    frames?: number;        // at most so many of an animation
}

export function readVtf(b: Bytes, { largest = 8192, scaled = false, frames: keep = 1 }: VtfOptions = {}): Image {
    const v = viewOf(b);
    need(b.length >= 64 && v.getUint32(0, true) === 0x00465456 && v.getUint32(4, true) === 7, 'not a texture');
    const minor = v.getUint32(8, true), header = v.getUint32(12, true);
    const width = v.getUint16(16, true), height = v.getUint16(18, true), flags = v.getUint32(20, true);
    const frames = v.getUint16(24, true), format = v.getUint32(52, true), mips = v.getUint8(56);
    need(minor <= 6 && header >= 63 && header <= b.length, 'texture header');
    need(width > 0 && height > 0 && width <= 16384 && height <= 16384 && frames >= 1 && frames <= 4096
        && mips >= 1 && mips <= 15 && (minor < 2 || v.getUint16(63, true) <= 1), 'texture dimensions');
    const cube = (flags & VTF_ENVMAP) !== 0;
    // Old cube maps carry a seventh face, a ball of the other six.
    const faces = !cube ? 1 : minor < 5 && v.getUint16(26, true) !== 0xffff ? 7 : 6;

    let at = -1;
    if (minor >= 3) {
        const n = v.getUint32(68, true);
        need(n <= 64 && 80 + 8 * n <= b.length, 'texture resources');
        for (let i = 0; i < n; i++) if ((v.getUint32(80 + 8 * i, true) & 0xffffff) === 0x30) at = v.getUint32(84 + 8 * i, true);
    }
    let whole = 0;
    for (let l = 0; l < mips; l++) whole += levelBytes(format, Math.max(1, width >> l), Math.max(1, height >> l)) * frames * faces;
    if (at < 0) {
        const tw = v.getUint8(61), th = v.getUint8(62);
        at = header + (tw * th > 0 ? levelBytes(v.getUint32(57, true), tw, th) : 0);
        // Some old writers sized the thumbnail differently; the images end the file.
        if (at + whole > b.length && header + whole <= b.length) at = b.length - whole;
    }
    need(at >= 63 && at + whole <= b.length, 'texture is cut short');

    const packing = BC[format] ?? (format === 24 || (scaled && format === 12) ? 'half' : 'rgba');
    if (packing === 'half') largest = Math.min(largest, 2048);
    const count = cube ? 6 : Math.min(frames, Math.max(1, keep));
    const layers: Bytes[][] = Array.from({ length: count }, () => []);
    let w = 0, h = 0;
    for (let l = mips - 1; l >= 0; l--) {
        const lw = Math.max(1, width >> l), lh = Math.max(1, height >> l), size = levelBytes(format, lw, lh);
        if (l === mips - 1 || Math.max(lw, lh) <= largest) {
            for (let k = 0; k < count; k++) {
                const src = part(b, at + (cube ? k : k * faces) * size, size);
                layers[k].unshift(packing === 'rgba' ? toRgba(src, format) : format === 12 ? spreadLight(src) : src);
            }
            w = lw; h = lh;
        }
        at += size * frames * faces;
    }
    return { width: w, height: h, packing, flags, layers };
}
