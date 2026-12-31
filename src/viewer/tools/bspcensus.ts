// Runs the viewer's map reader over a map folder, one JSON line per map: parsing, tree,
// lightmaps, geometry, overlays and static props, everything up to WebGL.
//   npx esbuild tools/bspcensus.ts --bundle --platform=node --format=esm --outfile=<tmp>/c.mjs
//   node <tmp>/c.mjs <maps dir> <out.jsonl> [maxMB] [name filter | file of names]
// Stops if free memory drops under 1.2 GB.
import { appendFileSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { freemem } from 'node:os';
import path from 'node:path';
import { BspFile } from '../src/bsp/bsp.js';
import { buildDecals } from '../src/bsp/decals.js';
import { Visibility } from '../src/bsp/visibility.js';
import { buildWorld } from '../src/bsp/world.js';
import { staticProps } from '../src/model/props.js';

const [dir, out, maxArg, filter] = process.argv.slice(2);
const maxBytes = (maxArg ? Number(maxArg) : 120) * 1048576;
const only = filter?.endsWith('.txt') ? new Set(readFileSync(filter, 'utf8').split(/\s+/).filter(Boolean)) : null;
const names = readdirSync(dir).filter((n) => n.toLowerCase().endsWith('.bsp') &&
    (only ? only.has(n.slice(0, -4)) : !filter || n.includes(filter))).sort();
writeFileSync(out, '');

for (const n of names) {
    const file = path.join(dir, n), size = statSync(file).size;
    const row: Record<string, unknown> = { map: n.slice(0, -4), mb: +(size / 1048576).toFixed(1) };
    if (size > maxBytes) row.result = 'skipped-large';
    else if (freemem() < 1.2 * 1073741824) row.result = 'stopped-lowmem';
    else {
        const buf = readFileSync(file), t0 = performance.now();
        row.version = buf.length >= 8 ? buf.readUInt32LE(4) : 0;
        try {
            const bsp = await BspFile.open(new Uint8Array(buf.buffer as ArrayBuffer, buf.byteOffset, buf.byteLength), n.slice(0, -4));
            const t1 = performance.now(), vis = new Visibility(bsp), world = buildWorld(bsp, vis, () => false);
            const t2 = performance.now(), decals = buildDecals(bsp, world, () => [64, 64]), props = await staticProps(bsp);
            Object.assign(row, { result: 'ok', hdr: bsp.hdr, lit: world.lit, triangles: world.indices.length / 3, batches: world.batches.length,
                pages: world.light.layers.length, clusters: vis.clusters, room: world.room !== null, sky: world.hasSky, decals: decals.batches.length,
                props: props.length, pak: bsp.pak?.length ?? 0, open: Math.round(t1 - t0), build: Math.round(t2 - t1), rest: Math.round(performance.now() - t2) });
        } catch (e) {
            row.result = 'fail';
            row.error = String(e instanceof Error ? e.message : e).slice(0, 160);
            row.at = e instanceof Error ? (e.stack ?? '').split('\n')[1]?.trim() : '';
        }
    }
    appendFileSync(out, JSON.stringify(row) + '\n');
    if (row.result === 'stopped-lowmem') break;
}
