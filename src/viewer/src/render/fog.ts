// The map's fog: one for the whole map, one for its miniature, and areas that change the
// map's fog while the camera is in them or after it has passed through them.
import { vec3 } from 'gl-matrix';
import { BspFile } from '../bsp/bsp.js';
import { Entity } from '../bsp/entities.js';

export interface Fog { color: Float32Array; range: Float32Array }
export const NO_FOG: Fog = { color: new Float32Array(4), range: new Float32Array(4) };
const MAX_AREAS = 1024;

export function fogOf(e: Entity | undefined, unit: number): Fog {
    const start = e?.number('fogstart', 0) ?? 0, end = e?.number('fogend', 0) ?? 0;
    if (e === undefined || end <= start || e.number('fogenable', 0) === 0) return NO_FOG;
    const c = e.vector('fogcolor') ?? [0, 0, 0];
    return {
        color: Float32Array.of(...[c[0], c[1], c[2]].map((x) => Math.max(0, Math.min(1, x / 255)) ** 2.2), Math.max(0, Math.min(1, e.number('fogmaxdensity', 1)))),
        range: Float32Array.of(start, 1 / Math.max(1, end - start), unit, 0),
    };
}

interface Area { lo: vec3; hi: vec3; enter: Fog | null; leave: Fog | null; inside: boolean }

export class WorldFog {
    public now: Fog;
    private areas: Area[] = [];

    constructor(bsp: BspFile) {
        const fogs = bsp.entities.filter((e) => e.classname === 'env_fog_controller');
        this.now = fogOf(fogs.find((e) => (e.number('spawnflags', 0) & 1) !== 0) ?? fogs[0], 1);
        const named = new Map(fogs.map((e) => [e.get('targetname').toLowerCase(), fogOf(e, 1)]));
        for (const e of bsp.entities) {
            if (!e.classname.startsWith('trigger_') || e.hidden || this.areas.length >= MAX_AREAS) continue;
            const on = (when: string) => named.get(e.actions.filter((a) => a.when === when && a.input === 'setfogcontroller').pop()?.parameter.trim().toLowerCase() ?? '') ?? null;
            const enter = on('onstarttouch') ?? on('ontrigger'), leave = on('onendtouch');
            const model = bsp.models[Number(/^\*(\d+)$/.exec(e.get('model'))?.[1])];
            if ((enter === null && leave === null) || model === undefined) continue;
            const o = e.vector('origin') ?? vec3.create();
            this.areas.push({ lo: vec3.add(vec3.create(), o, model.mins), hi: vec3.add(vec3.create(), o, model.maxs), enter, leave, inside: false });
        }
    }

    public at(eye: vec3): Fog {
        let entered: Fog | null = null;
        for (const a of this.areas) {
            const inside = [0, 1, 2].every((k) => eye[k] >= a.lo[k] && eye[k] <= a.hi[k]);
            if (inside === a.inside) continue;
            a.inside = inside;
            if (inside) entered = a.enter ?? entered;
            else this.now = a.leave ?? this.now;
        }
        if (entered !== null) this.now = entered;
        return this.now;
    }
}
