// The viewer's own LZMA (src/archive/lzma.ts) against Python's, on a real map:
//   npx esbuild tools/lzma_check.ts --bundle --platform=node --outfile=<tmp>.cjs
//   python tools/lzma_ref.py MAP.bsp > ref.txt && node <tmp>.cjs MAP.bsp ref.txt
// Prints one line per compressed lump and pakfile entry that differs, then a count.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { lzmaDecode, lzmaProps } from '../src/archive/lzma.js';
import { readZip, STORED, unpack } from '../src/archive/zip.js';
import { Bytes, part, viewOf } from '../src/bytes.js';

const [bspPath, refPath] = process.argv.slice(2);
const file = new Uint8Array(readFileSync(bspPath)) as Bytes;
const view = viewOf(file);
const sha = (b: Bytes) => createHash('sha256').update(b).digest('hex');

const got = new Map<string, string>();
let pak: Bytes | null = null, spent = 0, bytes = 0;
for (let i = 0; i < 64; i++) {
    const off = view.getInt32(8 + i * 16, true), len = view.getInt32(12 + i * 16, true);
    if (len <= 0) continue;
    const blob = part(file, off, len);
    if (i === 40) pak = blob;
    if (len < 17 || viewOf(blob).getUint32(0, false) !== 0x4C5A4D41) continue;   // 'LZMA'
    const t0 = performance.now();
    const out = lzmaDecode(blob.subarray(17), lzmaProps(blob.subarray(12, 17)), viewOf(blob).getUint32(4, true));
    spent += performance.now() - t0; bytes += out.length;
    got.set(`lump ${i}`, sha(out));
}
if (pak !== null)
    for (const e of readZip(pak))
        if (e.method !== STORED)
            got.set(`pak ${e.name.toLowerCase().replace(/\\/g, '/')}`, sha(unpack(e)));

let bad = 0, n = 0;
for (const line of readFileSync(refPath, 'utf8').split('\n')) {
    const m = /^(\S+) (.+) ([0-9a-f]{64})$/.exec(line.trim());
    if (m === null) continue;
    n++;
    const key = `${m[1]} ${m[2]}`;
    if (got.get(key) !== m[3]) { bad++; console.log(`DIFF ${key}: ${got.get(key) ?? 'missing'}`); }
}
console.log(`${n} reference digests, ${bad} differ, ${got.size} decoded here; lumps ${Math.round(bytes / 1048.576 / Math.max(spent, 1))} MB/s`);
process.exit(bad === 0 && n > 0 ? 0 : 1);
