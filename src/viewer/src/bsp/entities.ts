// The entity lump: blocks of "key" "value" lines. Only read, never executed; a brace
// inside a value is not a delimiter, so blocks are found line by line.
import { vec3 } from 'gl-matrix';

const MAX_ENTITIES = 65536;

export interface Action { when: string; target: string; input: string; parameter: string; delay: number }

export class Entity {
    private fields = new Map<string, string>();
    public readonly actions: Action[] = [];
    public switched: boolean | null = null;     // shown or hidden by what the map does at its start
    public add(key: string, value: string): void {
        key = key.toLowerCase();
        if (!this.fields.has(key)) this.fields.set(key, value);
        // An output: target, input, parameter, delay, how often; newer editors part them with ESC.
        const p = key.startsWith('on') ? value.split(value.includes('\x1b') ? '\x1b' : ',') : [];
        if (p.length >= 4) this.actions.push({ when: key, target: p[0].trim().toLowerCase(), input: p[1].trim().toLowerCase(), parameter: p[2], delay: parseFloat(p[3]) || 0 });
    }
    public get(key: string): string { return this.fields.get(key) ?? ''; }
    public get classname(): string { return this.get('classname').toLowerCase(); }
    public number(key: string, otherwise: number): number {
        const n = parseFloat(this.get(key));
        return Number.isFinite(n) && Math.abs(n) <= 1e7 ? n : otherwise;
    }
    public vector(key: string): vec3 | null {
        const p = this.get(key).trim().split(/\s+/).map(Number);
        return p.length >= 3 && p.slice(0, 3).every((x) => Number.isFinite(x) && Math.abs(x) <= 1e7)
            ? vec3.fromValues(p[0], p[1], p[2]) : null;
    }
    // Not drawn from the start: a mode that shows nothing, no opacity, or switched off.
    public get hidden(): boolean {
        if (this.switched === false) return true;
        const mode = this.number('rendermode', 0);
        return mode === 10 || (mode !== 0 && this.get('renderamt') !== '' && this.number('renderamt', 255) <= 0)
            || (this.switched === null && this.number('startdisabled', 0) === 1) || (this.number('effects', 0) & 32) !== 0;
    }
    // Colour (linear) and opacity an entity gives its faces.
    public tint(): [number, number, number, number] {
        const c = this.vector('rendercolor'), mode = this.number('rendermode', 0);
        const unit = (x: number) => Math.max(0, Math.min(1, x / 255));
        const alpha = mode === 0 ? 1 : unit(this.number('renderamt', 255));
        return c === null || (c[0] === 0 && c[1] === 0 && c[2] === 0) ? [1, 1, 1, alpha] : [unit(c[0]) ** 2.2, unit(c[1]) ** 2.2, unit(c[2]) ** 2.2, alpha];
    }
}

export function parseEntities(text: string): Entity[] {
    const out: Entity[] = [];
    let e: Entity | null = null;
    for (const raw of text.split('\n')) {
        const line = raw.trim();
        if (line === '{') e = new Entity();
        else if (line.startsWith('}')) {
            if (e !== null && out.length < MAX_ENTITIES) out.push(e);
            e = null;
        } else if (e !== null) {
            const m = /^"([^"]*)"\s*"(.*)"/.exec(line);
            if (m !== null) e.add(m[1], m[2]);
        }
    }
    return out;
}

// Entities by the name other entities call them; an asterisk at the end takes all that
// begin so.
class Names {
    private known = new Map<string, Entity[]>();
    private scans = 0;
    constructor(private all: Entity[]) {
        for (const e of all) {
            const n = e.get('targetname').toLowerCase(), same = this.known.get(n);
            if (n === '') continue;
            if (same === undefined) this.known.set(n, [e]); else same.push(e);
        }
    }
    public find(name: string): Entity[] {
        const known = this.known.get(name);
        if (known !== undefined || !name.endsWith('*') || this.scans++ > 256) return known ?? [];
        const start = name.slice(0, -1), found = this.all.filter((e) => e.get('targetname') !== '' && e.get('targetname').toLowerCase().startsWith(start));
        this.known.set(name, found);
        return found;
    }
}

// What the map does to itself in its first moments, directly or through relays: the rest
// of its logic never runs here.
export function firstActions(entities: Entity[]): Action[] {
    const names = new Names(entities), out: Action[] = [];
    let budget = 1 << 20;
    const fire = (from: Entity, when: RegExp, depth: number) => {
        for (const a of from.actions) {
            if (!when.test(a.when) || a.delay > 1 || out.length >= 4096 || budget <= 0) continue;
            out.push(a);
            const on = /^(enable|turnon)$/.test(a.input) ? true : /^(disable|turnoff|kill)$/.test(a.input) ? false : null;
            if (on === null && a.input !== 'trigger') continue;
            for (const e of names.find(a.target)) {
                budget--;
                if (on !== null) e.switched = on;
                else if (depth < 4 && e.classname === 'logic_relay' && !e.hidden) fire(e, /^ontrigger$/, depth + 1);
            }
        }
    };
    for (const e of entities) if (e.classname === 'logic_auto') fire(e, /^on(mapspawn|newgame|multinewmap|multinewround)$/, 0);
    return out;
}

// Rows of the rotation for Source's angles (pitch, yaw, roll in degrees), then the origin.
export type Placement = Float32Array;       // 12: x', y', z' rows of [r r r t]

export function placement(origin: ArrayLike<number>, angles: ArrayLike<number>, scale: ArrayLike<number> = [1, 1, 1]): Placement {
    const r = Math.PI / 180;
    const sp = Math.sin(angles[0] * r), cp = Math.cos(angles[0] * r);
    const sy = Math.sin(angles[1] * r), cy = Math.cos(angles[1] * r);
    const sr = Math.sin(angles[2] * r), cr = Math.cos(angles[2] * r);
    // Roll about X, then pitch about Y, then yaw about Z.
    return Float32Array.of(
        cy * cp * scale[0], (cy * sp * sr - sy * cr) * scale[1], (cy * sp * cr + sy * sr) * scale[2], origin[0],
        sy * cp * scale[0], (sy * sp * sr + cy * cr) * scale[1], (sy * sp * cr - cy * sr) * scale[2], origin[1],
        -sp * scale[0], cp * sr * scale[1], cp * cr * scale[2], origin[2]);
}
