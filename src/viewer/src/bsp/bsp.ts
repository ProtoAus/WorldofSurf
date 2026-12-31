// A Source map file: its lumps, unpacked once, and typed readers over them. Versions
// 19 to 21 and Strata's 25 (wider indices). The layouts are those our own WOS-Next
// reads (src/maps.rs, src/scene.rs there, GPL) and the Valve Developer Wiki describes.
import { unpackLzma } from '../archive/unpacker.js';
import { PackedFile, readZip } from '../archive/zip.js';
import { Bytes, cstring, need, part, text, viewOf } from '../bytes.js';
import { Action, Entity, firstActions, parseEntities } from './entities.js';

export const enum Lump {
    Entities = 0, Planes = 1, TexData = 2, Vertices = 3, Visibility = 4, Nodes = 5, TexInfo = 6, Faces = 7, Lighting = 8,
    Leaves = 10, Edges = 12, SurfEdges = 13, Models = 14, WorldLights = 15, LeafFaces = 16, DispInfo = 26,
    DispVerts = 33, Game = 35, Primitives = 37, PrimVerts = 38, PrimIndices = 39, Pak = 40, Cubemaps = 42,
    TexNames = 43, TexNameOffsets = 44, Overlays = 45, AmbientIndexHdr = 51, AmbientIndex = 52, LightingHdr = 53,
    WorldLightsHdr = 54, AmbientHdr = 55, Ambient = 56, FacesHdr = 58,
}
const WANTED = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 12, 13, 14, 15, 16, 26, 33, 35, 37, 38, 39, 42, 43, 44, 45, 51, 52, 53, 54, 55, 56, 58];
const HDR: Record<number, number> = { [Lump.Faces]: Lump.FacesHdr, [Lump.Lighting]: Lump.LightingHdr,
    [Lump.WorldLights]: Lump.WorldLightsHdr, [Lump.AmbientIndex]: Lump.AmbientIndexHdr, [Lump.Ambient]: Lump.AmbientHdr };

const HEADER = 8 + 64 * 16 + 4;
const MAX_LUMP = 512 * 1024 * 1024, MAX_TOTAL = 1536 * 1024 * 1024;
const LZMA_ID = 0x414d5a4c;     // 'LZMA'

export const SURF_SKY2D = 0x2, SURF_SKY = SURF_SKY2D | 0x4, SURF_HIDDEN = 0x40 | 0x80 | 0x100 | 0x200, SURF_BUMPLIGHT = 0x800, SURF_NODECALS = 0x2000;

interface Entry { offset: number; length: number; version: number }

// Both sets hold the same faces where a map has both; without its own faces the HDR light
// only fits a map that has no other.
const hasHdr = (e: Entry[]) => e[Lump.LightingHdr].length > 0 && (e[Lump.FacesHdr].length > 0 || e[Lump.Lighting].length <= 0);

export interface Face {
    plane: number;
    firstEdge: number; edges: number; texInfo: number; disp: number; style: number; lightOffset: number;
    lightMinS: number; lightMinT: number; lightW: number; lightH: number;       // luxels: one more than the stored sizes
    prims: number; firstPrim: number;
}

export interface TexInfo {
    s: Float32Array; t: Float32Array;           // texture axes: xyz and offset, in texels
    lightS: Float32Array; lightT: Float32Array; // the same in luxels
    flags: number; texData: number;
}

export interface TexData { name: string; width: number; height: number; reflectivity: [number, number, number] }
export interface Model { mins: Float32Array; maxs: Float32Array; head: number; firstFace: number; faces: number }

export function lowerPath(s: string): string { return s.trim().toLowerCase().replace(/\\/g, '/').replace(/\/{2,}/g, '/'); }

export class BspFile {
    public readonly version: number;
    public readonly wide: boolean;          // 32-bit edge, leaf face and leaf fields
    public readonly entities: Entity[];
    public readonly texData: TexData[] = [];
    public readonly texInfo: TexInfo[] = [];
    public readonly models: Model[] = [];
    public readonly hdr: boolean;           // shown with its HDR set, as the game does where there is one
    public primCoords: Bytes | null = null; // texture and light coordinates of the primitives' points
    public readonly start: Action[];        // what the map does when it starts
    public pak: PackedFile[] | null = null;

    private constructor(private entries: Entry[], private lumps: Map<number, Bytes>, version: number, public readonly name: string) {
        this.version = version;
        this.wide = version === 25;
        this.hdr = hasHdr(entries);
        this.entities = parseEntities(text(this.lump(Lump.Entities)));
        need(this.entities.length > 0, 'the map has no entities');
        this.start = firstActions(this.entities);

        const names = this.lump(Lump.TexNames), offsets = viewOf(this.lump(Lump.TexNameOffsets));
        const td = viewOf(this.lump(Lump.TexData));
        for (let p = 0; p + 32 <= td.byteLength; p += 32) {
            const id = td.getInt32(p + 12, true);
            this.texData.push({
                name: id >= 0 && id * 4 + 4 <= offsets.byteLength ? lowerPath(cstring(names, offsets.getUint32(id * 4, true), 260)) : '',
                width: Math.max(1, td.getInt32(p + 16, true)), height: Math.max(1, td.getInt32(p + 20, true)),
                reflectivity: [td.getFloat32(p, true), td.getFloat32(p + 4, true), td.getFloat32(p + 8, true)],
            });
        }
        const ti = this.lump(Lump.TexInfo), tv = viewOf(ti);
        const axes = (p: number) => Float32Array.of(tv.getFloat32(p, true), tv.getFloat32(p + 4, true), tv.getFloat32(p + 8, true), tv.getFloat32(p + 12, true));
        for (let p = 0; p + 72 <= ti.length; p += 72)
            this.texInfo.push({ s: axes(p), t: axes(p + 16), lightS: axes(p + 32), lightT: axes(p + 48),
                flags: tv.getInt32(p + 64, true), texData: tv.getInt32(p + 68, true) });
        const mv = viewOf(this.lump(Lump.Models));
        const three = (p: number) => Float32Array.of(mv.getFloat32(p, true), mv.getFloat32(p + 4, true), mv.getFloat32(p + 8, true));
        for (let p = 0; p + 48 <= mv.byteLength; p += 48)
            this.models.push({ mins: three(p), maxs: three(p + 12), head: mv.getInt32(p + 36, true),
                firstFace: mv.getInt32(p + 40, true), faces: mv.getInt32(p + 44, true) });
        need(this.models.length > 0, 'the map has no world');
    }

    // `end` cuts the file off there (the download so far): the pakfile is then left for attachPak.
    public static async open(file: Bytes, name: string, partial = false): Promise<BspFile> {
        const v = viewOf(file);
        need(file.length >= HEADER && v.getUint32(0, true) === 0x50534256, 'not a Source map');
        const version = v.getInt32(4, true);
        need(version >= 19 && version <= 21 || version === 25, `map version ${version} is not supported`);
        // Left 4 Dead 2 wrote version 21 with the lump's version in front of its offset.
        const moved = version === 21 && v.getUint32(8 + 4, true) >= HEADER && v.getUint32(8, true) < HEADER;
        const entries: Entry[] = [];
        for (let i = 0; i < 64; i++) {
            const at = (k: number) => v.getInt32(8 + 16 * i + 4 * k, true);
            entries.push(moved ? { version: at(0), offset: at(1), length: at(2) } : { offset: at(0), length: at(1), version: at(2) });
        }
        const lumps = new Map<number, Bytes>();
        let total = 0;
        // Only one set of lightmaps is shown: do not unpack the other.
        const hdr = hasHdr(entries);
        const other = new Set(Object.entries(HDR).map(([ldr, h]) => hdr && entries[h].length > 0 ? Number(ldr) : h));
        await Promise.all(WANTED.map(async (i) => {
            const e = entries[i];
            if (e.length <= 0 || other.has(i)) return;
            const packed = part(file, e.offset, e.length);
            const h = viewOf(packed);
            if (i === Lump.Game || packed.length < 17 || h.getUint32(0, true) !== LZMA_ID) {
                total += packed.length;
                lumps.set(i, packed);
                return;
            }
            const size = h.getUint32(4, true);
            total += size;
            need(size <= MAX_LUMP && total <= MAX_TOTAL, 'the map unpacks to more than this page can hold');
            lumps.set(i, await unpackLzma(packed.subarray(17), packed.subarray(12, 17), size));
        }));
        const bsp = new BspFile(entries, lumps, version, name);
        bsp.primCoords = (await bsp.gameLump('pmti').catch(() => null))?.data ?? null;
        if (!partial) bsp.attachPak(file);
        return bsp;
    }

    public attachPak(file: Bytes): void {
        const e = this.entries[Lump.Pak];
        try { this.pak = e.length > 0 ? readZip(part(file, e.offset, e.length)) : []; } catch (err) {
            console.warn('The map’s packed files cannot be read', err);
            this.pak = [];
        }
    }

    private raw(i: number): Bytes { return this.lumps.get(i) ?? new Uint8Array(0); }

    // A lump by its LDR number: the HDR twin when that is the one the map has.
    public lump(i: Lump): Bytes {
        const twin = this.hdr ? HDR[i] : undefined;
        return twin !== undefined && this.lumps.has(twin) ? this.raw(twin) : this.raw(i);
    }

    public lumpVersion(i: Lump): number {
        const twin = this.hdr ? HDR[i] : undefined;
        return this.entries[twin !== undefined && this.lumps.has(twin) ? twin : i].version;
    }

    public get worldspawn(): Entity { return this.entities.find((e) => e.classname === 'worldspawn') ?? this.entities[0]; }

    // Compiled average colours by material name, for stand-in textures (bsp-palette.ts).
    public get reflectivity(): Map<string, [number, number, number]> {
        return new Map(this.texData.map((t) => [t.name, t.reflectivity]));
    }

    public faces(): Face[] {
        const b = this.lump(Lump.Faces), v = viewOf(b);
        const wide = this.lumpVersion(Lump.Faces) === 2 || (this.wide && b.length % 72 === 0 && b.length % 56 !== 0);
        const out: Face[] = [];
        for (let p = 0; p + (wide ? 72 : 56) <= b.length; p += wide ? 72 : 56) {
            const q = wide ? p + 12 : p;        // from the styles on both records run alike
            out.push({
                plane: wide ? v.getUint32(p, true) : v.getUint16(p, true),
                firstEdge: v.getInt32(wide ? p + 8 : p + 4, true),
                edges: wide ? v.getInt32(p + 12, true) : v.getInt16(p + 8, true),
                texInfo: wide ? v.getInt32(p + 16, true) : v.getInt16(p + 10, true),
                disp: wide ? v.getInt32(p + 20, true) : v.getInt16(p + 12, true),
                style: v.getUint8(q + 16), lightOffset: v.getInt32(q + 20, true),
                lightMinS: v.getInt32(q + 28, true), lightMinT: v.getInt32(q + 32, true),
                lightW: v.getInt32(q + 36, true) + 1, lightH: v.getInt32(q + 40, true) + 1,
                prims: wide ? v.getUint32(p + 60, true) >>> 1 : v.getUint16(p + 48, true) & 0x7fff,
                firstPrim: wide ? v.getUint32(p + 64, true) : v.getUint16(p + 50, true),
            });
        }
        return out;
    }

    // One of the game lump's records by its four letters, unpacked.
    public async gameLump(id: string): Promise<{ version: number; data: Bytes } | null> {
        const e = this.entries[Lump.Game], lump = this.raw(Lump.Game);
        if (lump.length < 4) return null;
        const v = viewOf(lump);
        const count = v.getUint32(0, true);
        need(count <= 256 && 4 + count * 16 <= lump.length, 'game lump directory is damaged');
        for (let i = 0; i < count; i++) {
            const p = 4 + 16 * i;
            const name = String.fromCharCode(lump[p + 3], lump[p + 2], lump[p + 1], lump[p]);
            if (name !== id) continue;
            // Offsets count from the start of the file; console ports count from the lump.
            let start = v.getUint32(p + 8, true);
            const size = v.getUint32(p + 12, true);
            if (start >= e.offset) start -= e.offset;
            const version = v.getUint16(p + 6, true);
            if ((v.getUint16(p + 4, true) & 1) === 0) return { version, data: part(lump, start, size) };
            need(start + 17 <= lump.length, 'game lump is cut short');
            const packed = lump.subarray(start);
            const h = viewOf(packed);
            const full = h.getUint32(4, true), length = h.getUint32(8, true);
            need(h.getUint32(0, true) === LZMA_ID && full <= MAX_LUMP, 'game lump is damaged');
            return { version, data: await unpackLzma(part(packed, 17, Math.min(length, packed.length - 17)), packed.subarray(12, 17), full) };
        }
        return null;
    }
}
