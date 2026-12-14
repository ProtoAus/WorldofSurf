// Browser-free checks for folder selection and the texture fallback. No Steam installation needed.
import assert from 'node:assert/strict';
import { bspPalette } from '../src/bsp-palette.js';
import { readFileSync } from 'node:fs';
import { contentReport, indexColour, loadIndex, patternName } from '../src/content.js';
import { geometryEnd, readMap } from '../src/stream.js';
import { missingMaterial, missingTexture, parsePalette } from '../src/missing.js';

function namedFile(name: string, path: string, content = ''): File {
    return Object.defineProperty(new File([content], name), 'webkitRelativePath', { value: path });
}
const files = (...entries: File[]): FileList => entries as unknown as FileList;
const name = 'surf_centipedes';
const leaf = `${name}.bsp`;
const check = async () => {
    // SaveManager runs its obsolete-key cleanup at import time.
    Object.defineProperty(globalThis, 'window', { value: { localStorage: { length: 0, removeItem() {} } } });
    await import('../vendor/noclip/src/SourceEngine/Main.js');
    const { Fetcher, GameFiles, MapFileSystem, validMapName } = await import('../src/files.js');
    const { Store } = await import('../src/store.js');
    const { default: Slice } = await import('../vendor/noclip/src/ArrayBufferSlice.js');
    // Two 1x1 RGBA frames in a synthetic VTF 7.6 AXC image, each in a
    // single raw Zstd block. Decoding must not mutate the archive bytes.
    const { decodeStrata } = await import('../src/strata.js');
    const image = Buffer.alloc(138);
    image.write('VTF'); image.writeUInt32LE(7, 4); image.writeUInt32LE(6, 8); image.writeUInt32LE(96, 12);
    image.writeUInt16LE(1, 16); image.writeUInt16LE(1, 18); image.writeUInt16LE(2, 24); image[56] = 1;
    image.writeUInt32LE(2, 68); image.write('AXC', 80); image.writeUInt32LE(96, 84);
    image.writeUInt32LE(0x30, 88); image.writeUInt32LE(112, 92);
    image.writeUInt32LE(12, 96); image.writeUInt16LE(93, 102);
    image.writeUInt32LE(13, 104); image.writeUInt32LE(13, 108);
    image.set([0x28, 0xb5, 0x2f, 0xfd, 0x20, 4, 33, 0, 0, 1, 2, 3, 4], 112);
    image.set([0x28, 0xb5, 0x2f, 0xfd, 0x20, 4, 33, 0, 0, 5, 6, 7, 8], 125);
    const compressed = new Slice(image.buffer, image.byteOffset, image.byteLength);
    const decoded = decodeStrata(compressed);
    assert.deepEqual([...decoded.createTypedArray(Uint8Array, 88)], [1, 2, 3, 4, 5, 6, 7, 8]);
    assert.equal(decoded.createDataView().getUint32(8, true), 5);
    assert.equal(image[8], 6);
    image[117] = 5; assert.throws(() => decodeStrata(compressed), /Strata/);
    image[117] = 4; image[102] = 0; assert.throws(() => decodeStrata(compressed), /Strata/);
    image[102] = 93; image[108] = 14; assert.throws(() => decodeStrata(compressed), /Strata/);
    // Minimal VPK v2: one preload byte plus an embedded (0x7fff) chunk.
    const tree = Buffer.from('vtf\0materials\0test\0');
    const archive = Buffer.alloc(28 + tree.length + 18 + 1 + 3 + 2);
    archive.writeUInt32LE(0x55aa1234); archive.writeUInt32LE(2, 4);
    archive.writeUInt32LE(archive.length - 30, 8); archive.writeUInt32LE(2, 12);
    tree.copy(archive, 28);
    const offset = 28 + tree.length;
    archive.writeUInt16LE(1, offset + 4); archive.writeUInt16LE(0x7fff, offset + 6);
    archive.writeUInt32LE(2, offset + 12); archive.writeUInt16LE(0xffff, offset + 16);
    archive[offset + 18] = 1; archive[archive.length - 2] = 2; archive[archive.length - 1] = 3;
    const local = new GameFiles();
    const inline = Object.defineProperty(new File([archive], 'pak01_dir.vpk'), 'webkitRelativePath', { value: 'portal2/pak01_dir.vpk' });
    const [portal] = await local.addList(files(inline, namedFile('gameinfo.txt', 'portal2/gameinfo.txt')));
    const reader = new Fetcher(local);
    const source = new MapFileSystem(reader, new Store('test', 0), false);
    source.vpk.push(await reader.mountVPK(portal.vpks[0]));
    const entry = await source.fetchFileData('materials/test.vtf');
    assert.deepEqual([...entry!.createTypedArray(Uint8Array)], [1, 2, 3]);
    const network = globalThis.fetch;
    globalThis.fetch = async () => new Response('not found', { status: 404 });
    assert.equal(await loadIndex(), null);
    globalThis.fetch = async () => new Response(readFileSync('../release/site/viewer-index.json', 'utf8'));
    const index = await loadIndex();
    assert(index);
    globalThis.fetch = network;
    const indexFiles = new Set<string>(['materials/stone/stonewall032a.vtf', 'materials/cats/fur1_nrm.vtf',
        'models/props_foliage/forestrock_cluster01.mdl', 'models/props/de_venice/bagno_chair/bagno_chair.mdl']);
    const advice = contentReport(index, 'surf_artois', indexFiles, new Set());
    assert.deepEqual(advice.recommended, ['CS:GO']);
    assert.equal(advice.unshipped, 1);
    assert.deepEqual(advice.boot.sort(), ['HL2', 'HL2:EP2']);
    assert.equal(contentReport(index, 'surf_artois', new Set(['materials/stone/stonewall032a.vtf']), new Set()).recommended.length, 0);
    assert.deepEqual(contentReport(index, 'constructor', new Set(), new Set()).recommended, []);
    assert.equal(contentReport(index, 'surf_artois', indexFiles, new Set(['CS:GO'])).recommended.length, 0);
    assert.equal(contentReport(index, 'surf_artois', new Set(['materials/cats/fur1_nrm.vtf']), new Set()).recommended.length, 0);
    assert.deepEqual(indexColour('004080tff8040', true), [0, 32, 32]);
    assert.deepEqual(indexColour('004080tff8040', false), [0, 64, 128]);
    assert.equal(patternName('stone/stonewall032a'), 'concrete');
    assert.equal(patternName('template'), 'cracks');
    const fs = new MapFileSystem(null!, new Store('test', 0), false);
    fs.index = index;
    const tile = await fs.fetchFileData('materials/stone/stonewall032a.vtf');
    assert.equal(fs.indexed.size, 1);
    assert(Math.abs(tile!.createDataView().getUint8(0x50) - 159) < 3);
    const original = new Slice(Uint8Array.from([1, 2, 3]).buffer);
    fs.addPakFile([{filename: 'Materials/Stone/STONEWALL032A.vtf', data: original, compressionMethod: 0}]);
    assert.equal(await fs.fetchFileData('materials/stone/stonewall032a.vtf'), original);
    assert.equal(await fs.fetchFileData('materials/_hl2/stone/stonewall032a.vtf'), original);
    fs.addPakFile([{filename: 'materials/real/window.vmt', data: original, compressionMethod: 0}]);
    assert.equal(await fs.fetchFileData('materials/maps/example/real/window_0_-1_2.vmt'), original);
    assert.equal(await fs.fetchFileData('materials/materials/_hl2/real/window.vmt'), original);
    const cold = new MapFileSystem(null!, new Store('empty', 0), false);
    cold.preview = true;
    assert.equal((await cold.fetchFileData('materials/metal/metalgrate013a.vtf'))?.createDataView().getUint16(0x10, true), 32);
    const pack = (folder: string) => files(...['pak01_dir.vpk', 'gameinfo.txt'].map(p => namedFile(p, `${folder}/${p}`)));
    assert.deepEqual(await new GameFiles().addList(pack('CS2/game/csgo')), []);
    for (const path of ['csgo', 'csgo legacy/csgo', 'common/Counter-Strike Global Offensive/csgo'])
        assert.match((await new GameFiles().addList(pack(path)))[0].game, /CS:GO Legacy/);
    assert.equal((await new GameFiles().addList(pack('Portal 2/portal2')))[0].game, 'Portal 2');
    const h = new DataView(new ArrayBuffer(2048));
    h.setUint32(0, 0x50534256, true);
    h.setUint32(648, 1100, true); h.setUint32(652, 948, true);
    assert.equal(geometryEnd(h, 2048), 1100);
    h.setUint32(8, 1099, true); h.setUint32(12, 2, true);
    assert.equal(geometryEnd(h, 2048), null, 'lump overlaps the ZIP');
    h.setUint32(12, 1, true);
    assert.equal(geometryEnd(h, 2049), null, 'not a trailing ZIP');
    const stream = new ReadableStream({ async start(c) {
        await new Promise(r => setTimeout(r, 50));
        c.enqueue(new Uint8Array(h.buffer, 0, 1100)); c.enqueue(new Uint8Array(20000)); c.close();
    } });
    h.setUint32(652, 20000, true);
    let calls = 0;
    const data = await readMap(new Response(stream), 21100, () => {}, (_, end) => { calls++; assert.equal(end, 1100); });
    assert.equal(data.byteLength, 21100); assert.equal(calls, 1);
    await assert.rejects(readMap(new Response(h.buffer), 2200, () => {}, () => {}), /incomplete/);
    for (const size of [0, 1500]) {
        const fallback = await readMap(new Response(h.buffer), size, () => {}, () => assert.fail('not a complete header'));
        assert.deepEqual(new Uint8Array(fallback), new Uint8Array(h.buffer));
    }
    const lookups = new Map<string, number>();
    function handle(name: string): FileSystemDirectoryHandle {
        return { name, async getDirectoryHandle(part: string) {
            const path = name + '/' + part;
            lookups.set(path, (lookups.get(path) ?? 0) + 1);
            if (['Steam/steamapps', 'Steam/steamapps/common', 'Steam/steamapps/common/csgo legacy',
                'Steam/steamapps/common/csgo legacy/csgo'].includes(path)) return handle(path);
            throw new Error('not present');
        }, async getFileHandle(leaf: string) {
            if (!name.endsWith('/csgo') || !['gameinfo.txt', 'pak01_dir.vpk'].includes(leaf)) throw new Error('missing');
            return { getFile: () => new File([], leaf) };
        } } as unknown as FileSystemDirectoryHandle;
    }
    assert.match((await new GameFiles().addHandle(handle('Steam')))[0].game, /CS:GO Legacy/);
    assert.equal(lookups.get('Steam/steamapps/common'), 1);
    const maps = new GameFiles();
    assert(validMapName(name));
    assert(!validMapName('surf_bad/other') && !validMapName('x..bsp') && !validMapName('..'));
    assert.deepEqual(await maps.addList(files(namedFile('a.txt', 'unrelated/a.txt'))), []);
    assert.equal(maps.mounts.length, 0, 'invalid selections are not mounted');
    const css = namedFile('cstrike_pak_dir.vpk', 'Steam/steamapps/common/Counter-Strike Source/cstrike/cstrike_pak_dir.vpk');
    const cssMap = namedFile(leaf, `Steam/steamapps/common/Counter-Strike Source/cstrike/maps/${leaf}`, 'steam');
    const mounted = await maps.addList(files(css, cssMap));
    assert.equal(mounted[0].game, 'Counter-Strike: Source');
    assert.equal(await maps.findMap(name, true), null);
    assert.equal(await maps.findMap(name, false), cssMap);
    const wosMap = namedFile(leaf, `WOS/ftesurf/maps/${leaf.toUpperCase()}`, 'WOS');
    const palette = namedFile('matcolours.txt', 'WOS/ftesurf/scripts/matcolours.txt', 'brick/wall 449966 -\n');
    assert.equal(await maps.addMapList(files(wosMap, palette), 'surf_other'), false);
    assert(await maps.addMapList(files(wosMap, palette), name));
    assert.equal(await maps.findMap(name, true), wosMap);
    assert.equal(await maps.file(maps.mounts[0].palette!), palette);
    const loose = new File(['loose'], leaf);
    assert(!maps.useMapFile(new File(['wrong'], 'surf_other.bsp'), name));
    assert(maps.useMapFile(loose, name));
    assert.equal(await maps.findMap(name, true), loose);
    assert(await maps.addMapList(files(namedFile(leaf, `maps/${leaf}`, 'maps')), name));
    assert.notEqual(await maps.findMap(name, true), loose, 'most recent explicit selection wins');

    assert.deepEqual([...parsePalette('# comment\nBrick/Wall 449966 -\nbad xyz -\n')], [['brick/wall', [68, 153, 102]]]);
    assert.deepEqual([...bspPalette(new Map([['wall', [1, 0.25, 0]], ['empty', [0, 0, 0]], ['bad', [NaN, 0, 0]]]))],
        [['wall', [255, 137, 0]]]);
    const tex = missingTexture('brick/wall', [68, 153, 102]);
    const v = tex.createDataView();
    assert.equal(v.getUint16(0x10, true), 32);
    assert.equal(v.getUint8(0x38), 6);
    assert.equal(v.byteLength, 0x50 + (32 ** 2 + 16 ** 2 + 8 ** 2 + 4 ** 2 + 2 ** 2 + 1) * 4);
    const bytes = tex.createTypedArray(Uint8Array);
    const channel = [...bytes.subarray(bytes.length - 4096)].filter((_, i) => i % 4 === 1);
    assert(new Set(channel).size > 1, 'synthesized overlay has a pattern');
    assert(channel.every((g) => g > 120 && g < 170), 'pattern uses the indexed hue');
    assert.equal(missingTexture('brick/wall_normal').createDataView().getUint8(0x38), 1);
    assert.match(new TextDecoder().decode(missingMaterial('materials/materials/tools/toolsclip.vmt').createTypedArray(Uint8Array)), /%compiletrigger/);
    console.log('watch folder selection, palette and fallback texture checks passed');
};
void check().catch((e) => { console.error(e); process.exitCode = 1; });
