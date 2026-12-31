// Material scripts: nested blocks of keys and values, patches of other scripts, and
// blocks that apply to one kind of renderer. Which block wins follows WOS-Next's
// src/material.rs. Nothing in a script is executed; two proxies are read as numbers.
import { Bytes, need, text } from '../bytes.js';

interface Block { name: string; values: Map<string, string>; blocks: Block[] }

const MAX_SCRIPT = 1 << 20, MAX_DEPTH = 32;

function* tokens(s: string): Generator<string> {
    let i = 0;
    while (i < s.length) {
        const c = s[i];
        if (c <= ' ') { i++; continue; }
        if (c === '/' && s[i + 1] === '/') { i = s.indexOf('\n', i); if (i < 0) return; continue; }
        if (c === '"') {
            const end = s.indexOf('"', i + 1);
            yield '"' + s.slice(i + 1, end < 0 ? s.length : end);       // the mark tells "{" from {
            i = end < 0 ? s.length : end + 1;
            continue;
        }
        if (c === '{' || c === '}') { yield c; i++; continue; }
        let end = i + 1;
        if (c === '[') { end = s.indexOf(']', i) + 1; if (end === 0) end = s.length; }
        else while (end < s.length && s[end] > ' ' && s[end] !== '{' && s[end] !== '}' && s[end] !== '"') end++;
        yield s.slice(i, end);
        i = end;
    }
}

function parse(source: string): Block {
    need(source.length <= MAX_SCRIPT, 'material script is too large');
    const root: Block = { name: '', values: new Map(), blocks: [] };
    const open = [root];
    const words = tokens(source.replace(/^\ufeff/, '').split('\0')[0]);
    const bare = (w: string) => (w[0] === '"' ? w.slice(1) : w);
    for (let n = words.next(); !n.done; n = words.next()) {
        const top = open[open.length - 1];
        if (n.value === '}') { if (open.length > 1) open.pop(); continue; }
        if (n.value === '{') { if (open.length > MAX_DEPTH) break; const b = { name: '', values: new Map(), blocks: [] }; top.blocks.push(b); open.push(b); continue; }
        const key = bare(n.value).toLowerCase();
        if (key[0] === '[' && n.value[0] !== '"') continue;      // a platform condition after a value
        const next = words.next();
        if (next.done) break;
        if (next.value === '{') {
            // Colours are sometimes written {r g b} without quotes.
            if (/^(srgb\?)?\$(color2?|.*tint|fogcolor)$/.test(key)) {
                const parts = [];
                for (let c = words.next(); !c.done && c.value !== '}'; c = words.next()) parts.push(bare(c.value));
                if (!top.values.has(key)) top.values.set(key, `{${parts.join(' ')}}`);
                continue;
            }
            if (open.length > MAX_DEPTH) break;
            const b = { name: key, values: new Map(), blocks: [] };
            top.blocks.push(b);
            open.push(b);
        } else if (next.value === '}') { if (open.length > 1) open.pop(); }
        else if (!top.values.has(key)) top.values.set(key, bare(next.value).trim());
    }
    return root;
}

// How strongly a nested block overrides the script's own values on a PC of today; null: not for us.
function rank(name: string, shader: string, hdr: boolean): number | null {
    const suffix = name.startsWith(shader + '_') ? name.slice(shader.length + 1) : name;
    if (suffix === 'hdr_dx9') return hdr ? 4 : null;
    if (suffix === 'hdr') return hdr ? 3 : null;
    if (suffix === 'dx9') return 2;
    const m = /^(>=|<=|>|<|=)?dx(\d+)(_20b)?$/.exec(name);
    if (m === null || m[1] === undefined) return null;
    const level = Number(m[2]);
    const holds = { '>=': 98 >= level, '<=': 98 <= level, '>': 98 > level, '<': 98 < level, '=': 98 === level }[m[1]];
    return holds ? 1 : null;
}

export interface Proxy { name: string; args: Map<string, string> }

export class Vmt {
    constructor(public shader: string, private values: Map<string, string>, public proxies: Proxy[] = []) {}

    public get(key: string): string | undefined { const v = this.values.get(key); return v === '' ? undefined : v; }
    public set(key: string, value: string): void { this.values.set(key, value); }
    public entries(): IterableIterator<[string, string]> { return this.values.entries(); }
    public number(key: string, otherwise: number): number {
        const n = parseFloat((this.get(key) ?? '').replace(/^[[{]\s*/, ''));
        return Number.isFinite(n) ? n : otherwise;
    }
    public flag(key: string): boolean { return this.number(key, 0) !== 0 || this.get(key) === 'true'; }
    // [r g b] in 0..1, {r g b} in 0..255; one number stands for all three.
    public vector(key: string, otherwise: number[]): number[] {
        const s = this.get(key);
        if (s === undefined) return otherwise;
        const p = s.replace(/[[\]{}"]/g, ' ').trim().split(/\s+/).map(Number).filter(Number.isFinite);
        if (p.length === 0) return otherwise;
        const by = s.trimStart()[0] === '{' ? 1 / 255 : 1;
        return otherwise.map((_, i) => (p[i] ?? (p.length === 1 ? p[0] : otherwise[i] / by)) * by);
    }
}

function flatten(root: Block, hdr: boolean): Vmt {
    const block = root.blocks[0];
    need(block !== undefined, 'empty material script');
    const shader = block.name;
    const layers: [number, Map<string, string>][] = [[0, block.values]];
    const proxies: Proxy[] = [];
    for (const b of block.blocks) {
        if (b.name === 'proxies') for (const p of b.blocks) proxies.push({ name: p.name, args: p.values });
        else if (b.name === 'insert' || b.name === 'replace') layers.push([5, b.values]);
        else {
            const r = rank(b.name, shader, hdr);
            if (r === null) continue;
            layers.push([r, b.values]);
            for (const p of b.blocks) if (p.name === 'proxies') for (const q of p.blocks) proxies.push({ name: q.name, args: q.values });
        }
    }
    layers.sort((a, b) => a[0] - b[0]);
    const values = new Map<string, string>();
    for (const [, layer] of layers)
        for (const [k, v] of layer) {
            const q = k.indexOf('?');       // hdr?$key and ldr?$key
            if (q > 0) {
                const when = k.slice(0, q);
                if (when === (hdr ? 'hdr' : 'ldr') || when === 'srgb') values.set(k.slice(q + 1), v);
            } else values.set(k, v);
        }
    return new Vmt(shader, values, proxies);
}

export function materialPath(name: string, ext: string): string {
    let s = name.toLowerCase().replace(/\\/g, '/').split('/').filter((p) => p !== '' && p !== '.').join('/');
    if (s.startsWith('materials/')) s = s.slice(10);
    if (s.endsWith(ext)) s = s.slice(0, -ext.length);
    return `materials/${s}${ext}`;
}

// A script with the ones it patches underneath it.
export async function readVmt(name: string, hdr: boolean, read: (path: string) => Promise<Bytes | null>): Promise<Vmt | null> {
    const over: Vmt[] = [], seen = new Set<string>();
    let path = materialPath(name, '.vmt');
    for (let depth = 0; depth < 16; depth++) {
        if (seen.has(path)) return null;
        seen.add(path);
        const bytes = await read(path);
        if (bytes === null) return null;
        const vmt = flatten(parse(text(bytes)), hdr);
        const parent = vmt.get('include');
        if (vmt.shader !== 'patch' || parent === undefined) {
            for (const layer of over.reverse()) {
                for (const [k, v] of layer.entries()) if (k !== 'include') vmt.set(k, v);
                vmt.proxies.push(...layer.proxies);
            }
            return vmt;
        }
        over.push(vmt);
        path = materialPath(parent, '.vmt');
    }
    return null;
}
