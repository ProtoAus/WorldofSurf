// A VPK set: the directory once, then byte ranges of its numbered parts. Versions 1
// and 2 of the format, as described on the Valve Developer Wiki's VPK page.
import { Bytes, need, viewOf } from '../bytes.js';

const HERE = 0x7fff;        // the data follows the tree in the directory file itself
const MAX_FILES = 2000000;

interface Entry { part: number; offset: number; length: number; preload: Bytes }
export interface VpkDirectory { files: Map<string, Entry>; data: number }

export type ReadRange = (path: string, start: number, length: number) => Promise<Bytes>;

export function readVpkDirectory(b: Bytes): VpkDirectory {
    const v = viewOf(b);
    need(b.length >= 12 && v.getUint32(0, true) === 0x55aa1234, 'not a VPK directory');
    const version = v.getUint32(4, true);
    need(version === 1 || version === 2, `VPK version ${version}`);
    let p = version === 2 ? 28 : 12;
    const data = p + v.getUint32(8, true);
    need(data <= b.length, 'VPK tree is cut short');
    const files = new Map<string, Entry>();
    const word = () => {
        const start = p;
        while (p < data && b[p] !== 0) p++;
        need(p < data, 'VPK tree is damaged');
        let s = '';
        for (let i = start; i < p; i++) s += String.fromCharCode(b[i]);
        p++;
        return s.toLowerCase();
    };
    // Extension, folder, name: three nested lists, each ended by an empty string.
    for (let ext = word(); ext !== ''; ext = word())
        for (let dir = word(); dir !== ''; dir = word())
            for (let name = word(); name !== ''; name = word()) {
                const preload = v.getUint16(p + 4, true);
                need(p + 18 + preload <= data && files.size < MAX_FILES, 'VPK tree is damaged');
                files.set(`${dir === ' ' ? '' : dir + '/'}${name}${ext === ' ' ? '' : '.' + ext}`,
                    { part: v.getUint16(p + 6, true), offset: v.getUint32(p + 8, true), length: v.getUint32(p + 12, true),
                        preload: b.subarray(p + 18, p + 18 + preload) });
                p += 18 + preload;
            }
    return { files, data };
}

export class Vpk {
    constructor(private stem: string, private directory: VpkDirectory, private readRange: ReadRange) {}

    public has(path: string): boolean { return this.directory.files.has(path); }

    public async read(path: string): Promise<Bytes | null> {
        const e = this.directory.files.get(path);
        if (e === undefined) return null;
        const out = new Uint8Array(e.preload.length + e.length);
        out.set(e.preload);
        if (e.length > 0) {
            const here = e.part === HERE;
            const file = `${this.stem}_${here ? 'dir' : String(e.part).padStart(3, '0')}.vpk`;
            out.set(await this.readRange(file, (here ? this.directory.data : 0) + e.offset, e.length), e.preload.length);
        }
        return out;
    }
}
