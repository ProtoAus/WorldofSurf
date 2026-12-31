// Optional WOS metadata only. Never send a map's asset names or local paths.
import { Colour, hash } from './missing.js';

export interface ContentIndex {
    version: number;
    colours: Record<string, string>;
    folders: Record<string, string[]>;
    deps: Record<string, string[]>;
    absent: Record<string, string[]>;
    patterns: Record<string, string>;
    boot: Record<string, DataView>;
}

export async function loadIndex(): Promise<ContentIndex | null> {
    try {
        const response = await fetch('../viewer-index.json', { credentials: 'omit', priority: 'low' });
        if (!response.ok) return null;
        const data: Omit<ContentIndex, 'boot'> & {boot: Record<string, string>} = await response.json();
        if (data.version === 1 && data.colours && data.folders && data.deps && data.absent && data.patterns && data.boot) {
            for (const [name, tile] of Object.entries(data.patterns)) {
                const pixels = atob(tile);
                if (pixels.length !== 1024) return null;
                data.patterns[name] = pixels;
            }
            const boot: Record<string, DataView> = {};
            for (const [pack, encoded] of Object.entries(data.boot)) {
                const bytes = Uint8Array.from(atob(encoded), c => c.charCodeAt(0));
                if (bytes.length % 4) return null;
                boot[pack] = new DataView(bytes.buffer);
            }
            return { ...data, boot };
        }
    } catch { /* Offline, older site, disabled storage: BSP colours still work. */ }
    return null;
}

export function indexColour(entry: string | undefined, material: boolean): Colour | undefined {
    if (typeof entry !== 'string' || !/^[a-f0-9]{6}[-t]([a-f0-9]{6})?$/.test(entry)) return;
    const channel = (i: number) => {
        const c = parseInt(entry.slice(i, i + 2), 16);
        return material && entry.length > 7 ? Math.round(c * parseInt(entry.slice(i + 7, i + 9), 16) / 255) : c;
    };
    return [channel(0), channel(2), channel(4)];
}

// Same material families as gfx/misspattern. A leading word boundary in the
// game means 'not preceded by a letter' (template isn't a metal plate).
export function patternName(path: string): string {
    if (/glass|window/.test(path)) return 'glass';
    if (/brick|masonry|cinder/.test(path)) return 'brick';
    if (/wood|plank|crate|timber|bark/.test(path)) return 'wood';
    if (/metal|steel|(?:^|[^a-z])(iron|plate|pipe|rust|grate)|alumin|chrome|chainlink|copper|brass|girder/.test(path)) return 'metal';
    if (/grass|dirt|(?:^|[^a-z])(ground|mud|turf|leaf|sand)|moss|soil|lawn|hedge|leaves|foliage|gravel/.test(path)) return 'grass';
    if (/concrete|cement|plaster|stone|(?:^|[^a-z])(rock|tile)|asphalt|marble|granite|cliff|pavement|stucco/.test(path)) return 'concrete';
    return 'cracks';
}

export const gameNames: Record<string, string> = {
    'CS:GO': 'CS:GO Legacy (Source 1)', 'CS:S': 'Counter-Strike: Source', 'HL2': 'Half-Life 2',
    'HL2:EP1': 'Half-Life 2: Episode One', 'HL2:EP2': 'Half-Life 2: Episode Two', 'TF2': 'Team Fortress 2',
    'Portal': 'Portal', 'Portal 2': 'Portal 2',
};

// mapdeps deliberately omits the packs that the game always has at boot.
// Sorted 32-bit name fingerprints keep the extra hints small. They're advisory
// only (a collision must never affect a file read or count as a mounted pack).
function bootMatch(table: DataView, target: number): boolean {
    let lo = 0, hi = table.byteLength / 4;
    while (lo < hi) {
        const mid = (lo + hi) >>> 1, value = table.getUint32(mid * 4, true);
        if (value === target) return true;
        if (value < target) lo = mid + 1;
        else hi = mid;
    }
    return false;
}

// A directory match is a suggestion, NOT proof of a particular file. Never
// recommend all of Steam for a broad shared directory like materials/stone.
export function contentReport(index: ContentIndex | null, map: string, missing: ReadonlySet<string>, connected: Set<string>) {
    const absent = new Set(index && Object.hasOwn(index.absent, map) ? index.absent[map] : []);
    const deps = mapPacks(index, map);
    const suggestions = new Map<string, number>();
    const boot = new Set<string>();
    const packTables = Object.entries(index?.boot ?? {});
    let unshipped = 0, models = 0, unreadable = 0, unknown = 0;
    for (const path of missing) {
        if (path.endsWith(' (unreadable)')) { unreadable++; continue; }
        if (path.endsWith('.mdl')) models++;
        if (absent.has(path.replace(/^materials\//, '').replace(/\.vmt$/, ''))) { unshipped++; continue; }
        const target = hash(path);
        const packs = packTables.filter(([, names]) => bootMatch(names, target));
        if (packs.length) {
            for (const [pack] of packs) if (!connected.has(pack)) boot.add(pack);
            continue;
        }
        unknown++;
        let dir = path.slice(0, path.lastIndexOf('/'));
        while (index && dir.includes('/')) {
            const packs = index.folders[dir];
            if (packs) {
                const candidates = packs.filter(p => !connected.has(p));
                const preferred = candidates.filter(p => deps.includes(p));
                const group = preferred.length ? preferred : packs.length <= 2 ? candidates : [];
                for (const game of group) suggestions.set(game, (suggestions.get(game) ?? 0) + 1);
                break;
            }
            dir = dir.slice(0, dir.lastIndexOf('/'));
        }
    }
    const recommended = deps.filter(game => !connected.has(game) && unknown > 0);
    const optional = [...suggestions].filter(([game]) => !deps.includes(game) && !boot.has(game))
        .sort((a, b) => b[1] - a[1]).slice(0, 3).map(([game]) => game);
    return { recommended, boot: [...boot], optional, unshipped, models, unreadable };
}

export function mapPacks(index: ContentIndex | null, map: string): string[] {
    return index && Object.hasOwn(index.deps, map) ? index.deps[map] : [];
}
