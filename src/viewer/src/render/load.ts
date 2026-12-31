// From a parsed map to a scene on the card: scripts first (they decide how the geometry
// is cut), then geometry and light, then the textures. Props follow on their own, so the
// world is not kept waiting for them.
import { BspFile, Lump, SURF_SKY } from '../bsp/bsp.js';
import { buildDecals, decalMaterials } from '../bsp/decals.js';
import { Visibility } from '../bsp/visibility.js';
import { buildWorld, outlook } from '../bsp/world.js';
import { viewOf } from '../bytes.js';
import { MapFiles } from '../files.js';
import { Material, Materials, Slot, Texture } from '../material/materials.js';
import { loadProps } from '../model/props.js';
import { Gpu } from './gl.js';
import { Grade, loadGrades } from './grade.js';
import { Environment, MapScene } from './scene.js';

const MAX_CUBES = 1024;
const TILE = 128;           // texels a stand-in covers

// The cube maps the map was compiled with, fetched when something first mirrors them.
class Cubes implements Environment {
    public sky: [number, number, number] = [0.3, 0.4, 0.5];
    private cubes: { at: number[]; name: string; texture: Texture | null | undefined }[] = [];

    constructor(bsp: BspFile, files: MapFiles, private materials: Materials) {
        const v = viewOf(bsp.lump(Lump.Cubemaps));
        const names = new Map<string, string>();
        for (const p of files.inMap(/^materials\/maps\/.*\/c-?\d+_-?\d+_-?\d+(\.hdr)?\.vtf$/)) {
            const hdr = p.endsWith('.hdr.vtf');
            const key = /c(-?\d+_-?\d+_-?\d+)(\.hdr)?\.vtf$/.exec(p)![1];
            if (hdr === bsp.hdr || !names.has(key)) names.set(key, p.slice('materials/'.length, -4));
        }
        for (let p = 0; p + 16 <= v.byteLength && this.cubes.length < MAX_CUBES; p += 16) {
            const at = [0, 4, 8].map((k) => v.getInt32(p + k, true)), name = names.get(at.join('_'));
            if (name !== undefined) this.cubes.push({ at, name, texture: undefined });
        }
    }

    public nearest(at: ArrayLike<number>): Texture | null {
        let best = null, distance = Infinity;
        for (const c of this.cubes) {
            const d = (c.at[0] - at[0]) ** 2 + (c.at[1] - at[1]) ** 2 + (c.at[2] - at[2]) ** 2;
            if (d < distance) { distance = d; best = c; }
        }
        if (best === null) return null;
        if (best.texture === undefined) {
            const cube = best;
            cube.texture = null;
            void this.materials.texture(cube.name, true, { cube: true }).then((t) => { cube.texture = t; });
        }
        return best.texture ?? null;
    }

    public destroy(): void { this.materials.destroy(); }
}

export async function loadScene(gpu: Gpu, bsp: BspFile, files: MapFiles, geometry: boolean, wanted: () => boolean): Promise<MapScene | null> {
    const materials = new Materials(gpu, files, bsp.hdr);
    try {
        const names = new Set<string>();
        for (const f of bsp.faces()) {
            const ti = bsp.texInfo[f.texInfo];
            if (ti !== undefined && (ti.flags & SURF_SKY) === 0) names.add(bsp.texData[ti.texData]?.name ?? '');
        }
        if (!geometry) for (const n of decalMaterials(bsp)) names.add(n);
        const sky = geometry ? Promise.resolve([]) : materials.sky(bsp.worldspawn.get('skyname'));
        const grades = geometry ? Promise.resolve([]) : loadGrades(bsp, (p) => files.read(p));
        const table = new Map<string, Material>();
        await Promise.all([...names].map(async (n) => { if (n !== '') table.set(n, await materials.get(n)); }));
        if (!wanted()) { materials.destroy(); return null; }

        const vis = new Visibility(bsp);
        const mesh = buildWorld(bsp, vis, (n) => !['solid', 'cutout', 'none'].includes(table.get(n)?.pass ?? 'none'));
        // A stand-in tile repeats; the picture it stands for may have been a thousand texels wide.
        for (const [name, m] of table) {
            const size = m.standIn && bsp.texData.find((t) => t.name === name);
            if (size) for (let k = 0; k < 3; k++) { m.p[k] *= Math.max(1, size.width / TILE); m.p[4 + k] *= Math.max(1, size.height / TILE); }
        }
        const envs = new Cubes(bsp, files, materials);
        const faces = await sky, colours = await grades;
        await materials.settled();
        if (!wanted()) { materials.destroy(); return null; }
        const decals = geometry ? { vertices: new Float32Array(0), indices: new Uint32Array(0), batches: [] } : buildDecals(bsp, mesh, (name) => {
            const m = table.get(name), t = m?.textures[Slot.Base];
            return t ? [t.width * m!.decalScale, t.height * m!.decalScale] : null;
        });
        const scene = new MapScene(gpu, bsp, vis, mesh, decals, table, envs);
        if (faces.length === 6) scene.setSky(faces);
        if (colours.length > 0) scene.grade = new Grade(gpu.gl, colours);
        if (!geometry)
            void loadProps(gpu, bsp, vis, files, materials, mesh.room?.area ?? 0, outlook(bsp, vis), () => !scene.destroyed && wanted())
                .then(({ layer, missing }) => {
                    scene.missingObjects = missing;
                    if (scene.destroyed) layer?.destroy(); else scene.props = layer;
                })
                .catch((e) => { if (!scene.destroyed) console.warn('The map’s props cannot be shown', e); })
                .finally(() => { scene.propsReady = true; });
        return scene;
    } catch (e) {
        materials.destroy();
        throw e;
    }
}
