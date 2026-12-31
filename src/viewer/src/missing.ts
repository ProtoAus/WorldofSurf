// Missing base textures use a generated tile, tinted by the BSP or WOS colour
// index and lit by the map. No source image pixels are needed or reconstructed.
import { Bytes } from './bytes.js';

export const MISSING_DIR = 'materials/__missing/';

export function hash(s: string): number {
    let h = 2166136261;
    for (let i = 0; i < s.length; i++)
        h = Math.imul(h ^ s.charCodeAt(i), 16777619);
    return h >>> 0;
}

export type Colour = readonly [number, number, number];

export function parsePalette(text: string): Map<string, Colour> {
    const colours = new Map<string, Colour>();
    for (const line of text.split('\n')) {
        const m = /^([\w./+-]+) ([0-9a-f]{6}) /i.exec(line);
        if (!m) continue;
        const rgb = parseInt(m[2], 16);
        colours.set(m[1].toLowerCase(), [rgb >> 16, (rgb >> 8) & 255, rgb & 255]);
    }
    return colours;
}

function vtf(colour: Colour, tile?: number, pattern?: string, translucent = false): Bytes {
    const side = tile === undefined ? 4 : 32;
    let pixels = new Uint8Array(side * side * 4);
    for (let y = 0; y < side; y++) {
        for (let x = 0; x < side; x++) {
            const i = 4 * (y * side + x);
            const factor = pattern?.length === 1024 ? pattern.charCodeAt(i / 4) / 200
                : tile === undefined ? 1 : tile === 0 ? ((x + y) % 16 < 3 ? 0.81 : 1.045)
                : tile === 1 ? (((x >> 4) ^ (y >> 4)) ? 0.93 : 1.07)
                : (y % 16 < 2 || (x + (y < 16 ? 8 : 0)) % 16 < 2 ? 0.85 : 1.04);
            for (let c = 0; c < 3; c++) pixels[i + c] = Math.min(255, Math.round(colour[c] * factor));
            pixels[i + 3] = translucent ? 110 : 255;
        }
    }
    const levels = [pixels];
    for (let size = side; tile !== undefined && size > 1; size >>= 1) {
        const half = size >> 1;
        const smaller = new Uint8Array(half * half * 4);
        for (let y = 0; y < half; y++) for (let x = 0; x < half; x++) {
            const i = 4 * (2 * y * size + 2 * x);
            for (let c = 0; c < 4; c++) smaller[(y * half + x) * 4 + c] =
                Math.round((pixels[i + c] + pixels[i + c + 4] + pixels[i + c + 4 * size] + pixels[i + c + 4 * size + 4]) / 4);
        }
        levels.push(pixels = smaller);
    }
    // RGBA8888 VTF 7.2 stores image mips smallest first, without a thumbnail.
    const buf = new ArrayBuffer(0x50 + levels.reduce((n, level) => n + level.length, 0));
    const v = new DataView(buf);
    [0x56, 0x54, 0x46, 0].forEach((c, i) => v.setUint8(i, c));
    v.setUint32(0x04, 7, true);
    v.setUint32(0x08, 2, true);
    v.setUint32(0x0C, 0x50, true);
    v.setUint16(0x10, side, true);
    v.setUint16(0x12, side, true);
    if (translucent) v.setUint32(0x14, 0x2000, true); // EIGHTBITALPHA
    v.setUint16(0x18, 1, true);             // frames
    v.setFloat32(0x20, 0.5, true); v.setFloat32(0x24, 0.5, true); v.setFloat32(0x28, 0.5, true);
    v.setFloat32(0x30, 1, true);
    v.setUint32(0x34, 0, true);             // RGBA8888
    v.setUint8(0x38, levels.length);
    v.setUint32(0x39, 0xFFFFFFFF, true);    // no low-res image
    v.setUint16(0x41, 1, true);             // depth
    const bytes = new Uint8Array(buf);
    let offset = 0x50;
    for (const level of levels.reverse()) {
        bytes.set(level, offset);
        offset += level.length;
    }
    return bytes;
}

function hsl(h: number, s: number, l: number): [number, number, number] {
    const f = (n: number) => {
        const k = (n + h / 30) % 12;
        return Math.round(255 * (l - s * Math.min(l, 1 - l) * Math.max(-1, Math.min(k - 3, 9 - k, 1))));
    };
    return [f(0), f(8), f(4)];
}

export function missingTexture(path: string, indexed?: Colour, pattern?: string, translucent = false): Bytes {
    const name = path.slice(path.lastIndexOf('/') + 1);
    if (/(normals?|_nrm|_bump|_n|ssbump)$/.test(name) || path.includes('/bumps/')) return vtf([128, 128, 255]);
    if (path.startsWith('detail/') || name.endsWith('_detail')) return vtf([128, 128, 128]);
    if (path.startsWith('skybox/')) return vtf(/black|void/.test(name) ? [0, 0, 0] : /night|space|star|borealis|aurora|nebula|galaxy|moon/.test(name) ? [14, 18, 30] : [112, 134, 158]);
    const h = hash(path);
    const colour = indexed ?? hsl(h % 360, 0.14 + ((h >>> 8) % 12) / 100, 0.44 + ((h >>> 16) % 22) / 100);
    return vtf(colour, (h >>> 16) % 3, pattern, translucent);
}

export function missingMaterial(path: string, translucent = false): Bytes {
    if (path.startsWith('materials/materials/'))
        path = path.slice('materials/'.length);
    let text: string;
    if (path.startsWith('materials/tools/'))
        text = '"LightmappedGeneric" { "%compiletrigger" "1" }';
    else {
        const shader = path.startsWith('materials/models/') ? 'VertexLitGeneric' : 'LightmappedGeneric';
        // Effects are thin films in front of something, whatever they show.
        const alpha = /^materials\/(effects|sprites|particle)\//.test(path) ? ' "$translucent" "1" "$alpha" "0.2"' : translucent ? ' "$translucent" "1"' : '';
        text = `"${shader}" { "$basetexture" "${MISSING_DIR.slice('materials/'.length)}${path.slice('materials/'.length, -4)}"${alpha} }`;
    }
    return new TextEncoder().encode(text) as Bytes;
}
