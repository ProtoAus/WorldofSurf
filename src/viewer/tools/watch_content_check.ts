// Browser-free checks for folder selection and the texture fallback. No Steam installation needed.
import assert from 'node:assert/strict';
import { bspPalette } from '../src/bsp-palette.js';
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
    const { GameFiles, validMapName } = await import('../src/files.js');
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
