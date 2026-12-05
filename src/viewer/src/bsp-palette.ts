import { Colour } from './missing.js';

// Source's compiled reflectivity is linear RGB. Skip absent/invalid entries;
// the viewer can still generate a distinctive tile from the material's name.
export function bspPalette(entries: ReadonlyMap<string, Colour>): Map<string, Colour> {
    const palette = new Map<string, Colour>();
    const srgb = (v: number) => Math.round(255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055));
    for (const [name, [r, g, b]] of entries) {
        if (![r, g, b].every((c) => c >= 0 && c <= 1) || r + g + b === 0) continue;
        palette.set(name, [srgb(r), srgb(g), srgb(b)]);
    }
    return palette;
}
