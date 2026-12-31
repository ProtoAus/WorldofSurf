// A map's materials as the renderer draws them: which textures, how they are mixed, and
// how the result goes onto the picture. Every material resolves; what cannot be read
// becomes a stand-in (files.ts), so one bad file costs one surface.
import { Bytes } from '../bytes.js';
import { Gpu } from '../render/gl.js';
import { materialPath, readVmt, Vmt } from './vmt.js';
import { readVtf } from './vtf.js';

export interface Files {
    has(path: string): boolean;
    real(path: string): boolean;                // reading gives the file and not a stand-in
    read(path: string): Promise<Bytes | null>;
    unreadable(path: string): void;             // was found and could not be used
    standIn(path: string): Bytes;               // for a texture that failed so
}

export interface Texture { handle: WebGLTexture; width: number; height: number; frames: WebGLTexture[] }

export type Pass = 'solid' | 'cutout' | 'blend' | 'add' | 'modulate' | 'water' | 'refract' | 'none';

// What the shader is compiled for (shaders.ts).
export const enum Feature { Bump = 1, Second = 2, Detail = 4, Env = 8, Cutout = 16, Seamless = 32 }

export const enum Slot { Base, Light, Normal, Base2, BlendMap, Detail, Env, Mask, Normal2 }
export const PARAMS = 9;        // vec4s, in the order shaders.ts names them

export interface Material {
    name: string;
    shader: string;
    pass: Pass;
    features: number;
    twoSided: boolean;
    textures: (Texture | null)[];               // by Slot
    p: Float32Array;                            // PARAMS vec4s
    animate: ((seconds: number, m: Material) => void) | null;
    nearestEnv: boolean;                        // takes the cube map nearest to where it is used
    standIn: boolean;                           // its picture is a generated tile
    decalScale: number;
}

const PLAIN = 32;

const clamp = (x: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, x));

// `$basetexturetransform` "center x y scale x y rotate deg translate x y"
function transform(s: string | undefined): [number, number, number, number, number, number] {
    const m = /center\s+(\S+)\s+(\S+)\s+scale\s+(\S+)\s+(\S+)\s+rotate\s+(\S+)\s+translate\s+(\S+)\s+(\S+)/i.exec(s ?? '');
    if (m === null) return [1, 0, 0, 0, 1, 0];
    const [cx, cy, sx, sy, deg, tx, ty] = m.slice(1).map(Number);
    if (![cx, cy, sx, sy, deg, tx, ty].every(Number.isFinite)) return [1, 0, 0, 0, 1, 0];
    const c = Math.cos(deg * Math.PI / 180), r = Math.sin(deg * Math.PI / 180);
    return [c * sx, -r * sx, cx + tx - (c * sx * cx - r * sx * cy), r * sy, c * sy, cy + ty - (r * sy * cx + c * sy * cy)];
}

export class Materials {
    private textures = new Map<string, Promise<Texture | null>>();
    private scripts = new Map<string, Promise<Material>>();
    private loading: Promise<unknown>[] = [];

    constructor(private gpu: Gpu, private files: Files, private hdr: boolean) {}

    // Settles once every texture asked for so far is on the card or stood in for.
    public async settled(): Promise<void> {
        for (let n = -1; n !== this.loading.length;) {
            n = this.loading.length;
            await Promise.all(this.loading);
        }
    }

    public get(name: string): Promise<Material> {
        const key = materialPath(name, '.vmt');
        let m = this.scripts.get(key);
        if (m === undefined) {
            m = this.load(key).catch(() => this.plain(key));
            this.scripts.set(key, m);
        }
        return m;
    }

    private plain(name: string): Material {
        return { name, shader: 'unlitgeneric', pass: 'solid', features: 0, twoSided: false, textures: [], animate: null, nearestEnv: false, standIn: false, decalScale: 1,
            p: Float32Array.of(1, 0, 0, 0, 0, 1, 0, 0, 0.5, 0.5, 0.5, 1, ...new Array((PARAMS - 3) * 4).fill(0)) };
    }

    public texture(name: string, srgb: boolean, o: { scaled?: boolean; cube?: boolean; clamp?: boolean; sharp?: boolean; frames?: number } = {}): Promise<Texture | null> {
        const path = materialPath(name, '.vtf');
        const key = `${path}|${srgb ? 1 : 0}${o.scaled ? 'h' : ''}${o.cube ? 'c' : ''}${o.clamp ? 'e' : ''}${o.frames ?? 1}`;
        let t = this.textures.get(key);
        if (t === undefined) {
            t = (async () => {
                let bytes = await this.files.read(path);
                for (let tries = 0; bytes !== null && tries < 2; tries++) {
                    try {
                        const image = readVtf(bytes, { largest: this.gpu.largest, scaled: o.scaled, frames: o.frames });
                        if (o.cube && image.layers.length !== 6) return null;
                        const options = { srgb, cube: o.cube, clamp: o.clamp, sharp: o.sharp };
                        if (o.cube) return { handle: this.gpu.texture(image, options), width: image.width, height: image.height, frames: [] };
                        const frames = image.layers.map((_, i) => this.gpu.texture(image, options, i));
                        return { handle: frames[0], width: image.width, height: image.height, frames };
                    } catch {
                        this.files.unreadable(path);
                        if (o.cube) return null;
                        bytes = this.files.standIn(path);
                    }
                }
                return null;
            })();
            this.textures.set(key, t);
            this.loading.push(t);
        }
        return t;
    }

    // The six far pictures of a sky, in the order rt lf bk ft up dn.
    public async sky(name: string): Promise<(Texture | null)[]> {
        if (name === '') return [];
        return Promise.all(['rt', 'lf', 'bk', 'ft', 'up', 'dn'].map(async (side) => {
            const plainly = `${name}${side}`, wider = `${name}_hdr${side}`;
            const stem = [...(this.hdr ? [wider, plainly] : [plainly, wider]), `${name}_${side}`].map((n) => materialPath(`skybox/${n}`, '.vmt'))
                .find((p) => this.files.has(p)) ?? materialPath(`skybox/${name}${side}`, '.vmt');
            const v = await readVmt(stem, this.hdr, (p) => this.files.read(p)).catch(() => null);
            const file = (key: string) => { const f = v?.get(key); return f !== undefined && this.files.has(materialPath(f, '.vtf')) ? f : undefined; };
            const plain = file('$basetexture'), packed = file('$hdrcompressedtexture'), wide = file('$hdrbasetexture');
            if (this.hdr || plain === undefined) {
                if (packed !== undefined) return this.texture(packed, true, { scaled: true, clamp: true });
                if (wide !== undefined) return this.texture(wide, true, { clamp: true });
            }
            return this.texture(plain ?? v?.get('$basetexture') ?? stem.slice('materials/'.length, -4), true, { clamp: true });
        }));
    }

    public destroy(): void {
        for (const t of this.textures.values())
            void t.then((x) => { if (x !== null) this.gpu.release(x.frames.length > 0 ? x.frames : [x.handle]); });
        this.textures.clear();
    }

    private async load(path: string): Promise<Material> {
        const v = await readVmt(path, this.hdr, (p) => this.files.read(p));
        if (v === null) return this.plain(path);
        const shader = v.shader.replace(/_(dx\d+|hdr|bumpmap|nobump|hdr_dx9)$/, '');
        const m = this.plain(path);
        m.shader = shader;
        const p = m.p;
        const water = shader === 'water', refract = shader === 'refract';
        const model = shader === 'vertexlitgeneric' || v.flag('$model') || path.startsWith('materials/models/');
        const twoTexture = shader === 'unlittwotexture', ground = shader === 'worldvertextransition' || shader === 'lightmapped_4wayblend';
        const unlit = /^(unlit|sprite|sky|decalmodulate|modulate|monitorscreen|wireframe|windowimposter)/.test(shader);

        // Name, or undefined for what a script takes from the game while it runs.
        const named = (key: string) => {
            const s = v.get(key);
            return s === undefined || /^_rt_|^env_cubemap$|^\$|^\[/i.test(s) ? undefined : s;
        };
        const put = (slot: Slot, name: string | undefined, srgb: boolean, o = {}) => {
            if (name === undefined) return;
            this.loading.push(this.texture(name, srgb, o).then((t) => { m.textures[slot] = t; }));
        };
        const animated = v.proxies.find((x) => x.name === 'animatedtexture');
        const fps = animated ? clamp(parseFloat(animated.args.get('animatedtextureframerate') ?? '15') || 0, 0, 120) : 0;
        const moves = animated?.args.get('animatedtexturevar')?.toLowerCase() ?? '$basetexture';

        // The game's slowly burning surfaces: the glow's own picture, lit by nothing.
        const burning = v.flag('$emissiveblendenabled') && named('$basetexture') === undefined ? named('$emissiveblendbasetexture') : undefined;
        const baseName = burning ?? named('$basetexture') ?? (this.hdr ? named('$hdrbasetexture') ?? named('$hdrcompressedtexture') : undefined);
        if (burning !== undefined) {
            // Moving smoke dims it here and there. Editors size a script without $basetexture
            // like a picture of 32 texels, and mappers fit the surface to that.
            m.features |= Feature.Detail;
            put(Slot.Detail, named('$emissiveblendtexture'), false);
            this.loading.push(this.texture(burning, true).then((t) => {
                if (t) { p[0] *= t.width / PLAIN; p[1] *= t.width / PLAIN; p[4] *= t.height / PLAIN; p[5] *= t.height / PLAIN; }
            }));
        }
        m.standIn = baseName !== undefined && !this.files.real(materialPath(baseName, '.vtf'));
        const normalName = named('$normalmap') ?? named('$bumpmap');
        const sharp = v.flag('$pointsamplemagfilter');
        put(Slot.Base, baseName, true, { sharp, frames: fps > 0 && moves === '$basetexture' ? 64 : 1 });
        const second = twoTexture ? named('$texture2') : ground ? named('$basetexture2') : undefined;
        if (second !== undefined) { m.features |= Feature.Second; put(Slot.Base2, second, true); }
        if (ground && second !== undefined) put(Slot.BlendMap, named('$blendmodulatetexture'), false);
        // Bump light only where the map stores it, and to bend what water and glass show.
        if (normalName !== undefined && !unlit && (!model || water || refract)) {
            m.features |= Feature.Bump;
            put(Slot.Normal, normalName, false, { frames: fps > 0 && moves !== '$basetexture' ? 64 : 1 });
            if (ground) put(Slot.Normal2, named('$bumpmap2'), false);
        }
        if (named('$detail') !== undefined && burning === undefined && !water && !refract) { m.features |= Feature.Detail; put(Slot.Detail, named('$detail'), false); }
        const env = v.get('$envmap')?.toLowerCase();
        if (env !== undefined) {
            const cube = named('$envmap');
            if (env === 'env_cubemap') { m.features |= Feature.Env; m.nearestEnv = true; }
            else if (cube !== undefined) {
                const found = (this.hdr ? [`${cube}.hdr`, cube] : [cube, `${cube}.hdr`]).find((n) => this.files.has(materialPath(n, '.vtf')));
                if (found !== undefined) { m.features |= Feature.Env; put(Slot.Env, found, true, { cube: true }); }
            }
            // Without the pictures that say where it shines, it would shine all over.
            const guide = named('$envmapmask');
            if (m.standIn || (guide !== undefined && !this.files.real(materialPath(guide, '.vtf')))) { m.features &= ~Feature.Env; m.nearestEnv = false; }
            else if (m.features & Feature.Env) put(Slot.Mask, guide, false);
        }

        const alpha = clamp(v.number('$alpha', 1), 0, 1);
        const strength = burning !== undefined ? clamp(v.number('$emissiveblendstrength', 1), 0, 10) : 1;
        const tint = v.vector(burning !== undefined ? '$emissiveblendtint' : '$color2', v.vector('$color', [1, 1, 1])).map((x) => burning !== undefined ? clamp(x * strength, 0, 64) : clamp(x, 0, 16) ** 2.2);     // a tint is meant as it is seen
        const additive = v.flag('$additive') || (shader === 'sprite' && /^[3579]$/.test(v.get('$spriterendermode') ?? ''));
        if (v.flag('%compilenodraw') || v.flag('%compiletrigger') || v.flag('%compilehint') || v.flag('%compileskip') || v.flag('$no_draw')) m.pass = 'none';
        else if (water) m.pass = 'water';
        else if (refract) m.pass = 'refract';
        else if (shader === 'decalmodulate' || shader === 'modulate') m.pass = 'modulate';
        else if (additive) m.pass = 'add';
        else if (v.flag('$translucent') || alpha < 1 || v.flag('$vertexalpha')) m.pass = 'blend';
        else if (v.flag('$alphatest')) { m.pass = 'cutout'; m.features |= Feature.Cutout; }
        // Water with a script of its own for its underside is seen from one side each.
        m.twoSided = v.flag('$nocull') || (water && v.get('$bottommaterial') === undefined && v.number('$abovewater', 1) !== 0);
        m.decalScale = clamp(v.number('$decalscale', 1), 0.001, 64);

        p.set(transform(v.get(twoTexture ? '$texturetransform' : '$basetexturetransform')).slice(0, 3), 0);
        p.set(transform(v.get(twoTexture ? '$texturetransform' : '$basetexturetransform')).slice(3, 6), 4);
        const seamless = model ? 0 : clamp(v.number('$seamless_scale', 0), 0, 10);
        if (seamless > 0 && !twoTexture && !water && !refract) { m.features |= Feature.Seamless; p[0] = seamless; }
        p[3] = unlit || burning !== undefined || (!model && v.flag('%compilenolight')) ? 1 : 0;
        p[7] = m.features & Feature.Cutout ? clamp(v.number('$alphatestreference', 0.5), 0.01, 1) : 0;
        p.set([tint[0], tint[1], tint[2], alpha], 8);
        // With no picture at all, only what it mirrors is added.
        if (additive && baseName === undefined) p.fill(0, 8, 11);
        const envTint = v.vector('$envmaptint', [1, 1, 1]).map((x) => clamp(x, 0, 64));
        // Which channel says how much is mirrored: its own texture, the base's or the normal map's alpha.
        const mask = v.get('$envmapmask') !== undefined ? 1 : v.flag('$basealphaenvmapmask') ? (model ? 4 : 2) : v.flag('$normalmapalphaenvmapmask') && normalName ? 3 : 0;
        p.set([envTint[0], envTint[1], envTint[2], mask], 12);
        p.set([clamp(v.number('$envmapcontrast', 0), 0, 1), clamp(v.number('$envmapsaturation', 1), 0, 8),
            clamp(v.number('$fresnelreflection', refract ? 0 : 1), 0, 1), v.flag('$ssbump') ? 1 : 0], 16);
        const detailScale = v.vector('$detailscale', [4, 4]);
        p.set(burning !== undefined ? [1, 1, 1, 8] : [detailScale[0], detailScale[1], clamp(v.number('$detailblendfactor', 1), 0, 1), v.number('$detailblendmode', 0)], 20);
        const glow = v.vector('$selfillumtint', [1, 1, 1]).map((x) => clamp(x, 0, 64));
        p.set([glow[0], glow[1], glow[2], v.flag('$selfillum') ? 1 : 0], 24);
        p.set([twoTexture ? 1 : 0, v.flag('$nofog') ? 1 : 0, shader === 'windowimposter' ? 2 : baseName === undefined && unlit && (model ? (m.features & Feature.Env) !== 0 : env !== undefined) ? 1 : 0,
            m.pass === 'solid' || m.pass === 'cutout' ? 1 : ground && second === undefined && v.flag('$vertexalpha') ? -1 : 0], 28);
        if (water || refract) this.liquid(v, m, water);

        const scrolls = v.proxies.filter((x) => x.name === 'texturescroll').map((x) => {
            const num = (k: string, d: number) => { const n = parseFloat(x.args.get(k) ?? ''); return Number.isFinite(n) ? clamp(n, -1024, 1024) : d; };
            const to = (x.args.get('texturescrollvar') ?? '').toLowerCase();
            const a = num('texturescrollangle', 0) * Math.PI / 180, r = num('texturescrollrate', 1);
            return { bump: to.includes('bump') || to.includes('normal'), second: to.includes('2'), u: r * Math.cos(a), v: r * Math.sin(a) };
        });
        const base = scrolls.find((s) => !s.bump && !s.second), bump = scrolls.find((s) => s.bump), other = scrolls.find((s) => s.second);
        if (scrolls.length > 0 || fps > 0) {
            const u0 = p[2], v0 = p[6];
            m.animate = (time) => {
                // Only the fraction counts, and it stays exact after hours.
                const part = (rate: number) => { const x = rate * time; return x - Math.floor(x); };
                if (base) { p[2] = u0 + part(base.u); p[6] = v0 + part(base.v); }
                if (bump) { p[34] = part(bump.u); p[35] = part(bump.v); }
                if (other) { p[32] = part(other.u); p[33] = part(other.v); }
                if (fps > 0) for (const t of [m.textures[Slot.Base], m.textures[Slot.Normal]])
                    if (t && t.frames.length > 1) t.handle = t.frames[Math.floor(time * fps) % t.frames.length];
            };
        }
        return m;
    }

    // Water and glass keep their own colours where the others keep detail and glow.
    private liquid(v: Vmt, m: Material, water: boolean): void {
        const fog = v.vector('$fogcolor', [0.1, 0.16, 0.2]).map((x) => clamp(x, 0, 1));
        const seen = v.vector('$refracttint', [1, 1, 1]).map((x) => clamp(x, 0, 4));
        const shine = v.vector('$reflecttint', [1, 1, 1]).map((x) => clamp(x, 0, 4));
        const murk = v.flag('$fogenable') || v.get('$fogenable') === undefined ? clamp(v.number('$fogend', 512), 16, 16384) : 16384;
        m.p.set([fog[0], fog[1], fog[2], murk], 20);
        m.p.set([seen[0], seen[1], seen[2], clamp(v.number('$refractamount', water ? 0.5 : 0.2), -4, 4)], 24);
        if (water) m.p.set([shine[0], shine[1], shine[2], clamp(v.number('$reflectamount', 1), 0, 4)], 12);
        // Glass mirrors only when its script says so.
        else if (!(m.features & Feature.Env)) m.p.fill(0, 12, 15);
    }
}
