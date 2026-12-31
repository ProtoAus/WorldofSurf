// ZIP, as a map's pakfile and nothing else: the central directory, then a file on
// demand. Stored, deflated (fflate) and LZMA (method 14) members.
import { inflateSync } from 'fflate';
import { Bytes, cstring, need, part, viewOf } from '../bytes.js';
import { lzmaDecode, lzmaProps } from './lzma.js';

export const STORED = 0, DEFLATE = 8, LZMA = 14;
export const MAX_MEMBER = 256 * 1024 * 1024;
const MAX_MEMBERS = 200000;

export interface PackedFile {
    name: string;           // as written: case and slashes are the reader's business
    method: number;
    size: number;           // unpacked
    data: Bytes;            // packed
}

export function readZip(zip: Bytes): PackedFile[] {
    const v = viewOf(zip);
    let end = zip.length - 22;
    const lowest = Math.max(0, end - 65535);
    while (end >= lowest && v.getUint32(end, true) !== 0x06054b50) end--;
    need(end >= lowest, 'pakfile has no directory');
    const count = v.getUint16(end + 10, true);
    let p = v.getUint32(end + 16, true);
    const files: PackedFile[] = [];
    // The count is 16 bits: a pakfile of more files wraps it, so the signature ends the walk.
    while (p + 46 <= end && v.getUint32(p, true) === 0x02014b50 && files.length < MAX_MEMBERS) {
        const nameLength = v.getUint16(p + 28, true);
        const local = v.getUint32(p + 42, true), packed = v.getUint32(p + 20, true);
        if (local + 30 <= zip.length && v.getUint32(local, true) === 0x04034b50) {
            const start = local + 30 + v.getUint16(local + 26, true) + v.getUint16(local + 28, true);
            if (start + packed <= zip.length)
                files.push({ name: cstring(zip, p + 46, nameLength), method: v.getUint16(p + 10, true),
                    size: v.getUint32(p + 24, true), data: part(zip, start, packed) });
        }
        p += 46 + nameLength + v.getUint16(p + 30, true) + v.getUint16(p + 32, true);
    }
    need(files.length > 0 || count === 0, 'pakfile directory is damaged');
    return files;
}

// The LZMA member's own header: version, size of the properties (5), the properties.
export function zipLzma(f: PackedFile): { stream: Bytes; props: Bytes } {
    const v = viewOf(f.data);
    need(f.data.length >= 9 && v.getUint16(2, true) === 5, 'bad LZMA member');
    return { stream: f.data.subarray(9), props: f.data.subarray(4, 9) };
}

export function unpack(f: PackedFile): Bytes {
    need(f.size <= MAX_MEMBER, 'packed file is too large');
    switch (f.method) {
    case STORED: return f.data;
    case DEFLATE: {
        const out = inflateSync(f.data, { out: new Uint8Array(f.size) }) as Bytes;
        need(out.length === f.size, 'short deflate member');
        return out;
    }
    case LZMA: {
        const { stream, props } = zipLzma(f);
        return lzmaDecode(stream, lzmaProps(props), f.size);
    }
    }
    throw new Error(`packed with method ${f.method}`);
}
