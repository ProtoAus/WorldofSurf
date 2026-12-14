// Game files: the BSP and Valve content the page reads from the viewer's own
// disk. Nothing is uploaded; a VPK is read by slices, so a 1.3 GB CS:S set
// costs only the textures the map names.
import ArrayBufferSlice from '../vendor/noclip/src/ArrayBufferSlice.js';
import { DataFetcher, NamedArrayBufferSlice } from '../vendor/noclip/src/DataFetcher.js';
import { LooseMount, SourceFileSystem } from '../vendor/noclip/src/SourceEngine/Main.js';
import { parseVPKDirectory, VPKMount } from '../vendor/noclip/src/SourceEngine/VPK.js';
import { decompressZipFileEntry, ZipFile, ZipFileEntry } from '../vendor/noclip/src/ZipFile.js';
import { ContentIndex, indexColour, patternName } from './content.js';
import { Colour, MISSING_DIR, missingMaterial, missingTexture } from './missing.js';
import { Store } from './store.js';
import { decodeStrata } from './strata.js';

export const LOCAL = 'local:';

// A file: a File from the folder the viewer picked, or (on this machine only)
// a range-fetched one from tools/serve.py --steam.
export interface Readable {
    readonly size?: number;
    slice(start: number, end: number): { arrayBuffer(): Promise<ArrayBuffer> };
    arrayBuffer(): Promise<ArrayBuffer>;
}

// A file by a path relative to whatever folder the viewer picked.
interface Source {
    file(path: string): Promise<Readable | null>;
    list(dir: string): Promise<string[]>;      // every file under dir/, relative to dir
}

class HttpFile implements Readable {
    constructor(private url: string) {}
    public slice(start: number, end: number) {
        return { arrayBuffer: async () => {
            const r = await fetch(this.url, { headers: { Range: `bytes=${start}-${end - 1}` } });
            if (r.status !== 206 && r.status !== 200) throw new Error(`${this.url}: ${r.status}`);
            return r.arrayBuffer();
        } };
    }
    public async arrayBuffer(): Promise<ArrayBuffer> {
        return (await fetch(this.url)).arrayBuffer();
    }
}

export class HttpSource implements Source {
    constructor(private base: string) {}
    public async file(path: string): Promise<Readable | null> {
        const url = this.base + path.split('/').map(encodeURIComponent).join('/');
        const r = await fetch(url, { method: 'HEAD' });
        return r.ok ? new HttpFile(url) : null;
    }
    public async list(): Promise<string[]> { return []; }
}

class HandleSource implements Source {
    constructor(private root: FileSystemDirectoryHandle) {}

    // A texture lookup shouldn't walk steamapps/common again for every VPK
    // part. Share in-flight directory lookups within this one user selection.
    private readonly dirs = new Map<string, Promise<FileSystemDirectoryHandle | null>>();
    private dir(path: string): Promise<FileSystemDirectoryHandle | null> {
        if (!path) return Promise.resolve(this.root);
        let pending = this.dirs.get(path);
        if (!pending) {
            const slash = path.lastIndexOf('/');
            pending = this.dir(slash < 0 ? '' : path.slice(0, slash))
                .then(d => d ? d.getDirectoryHandle(path.slice(slash + 1)) : null)
                .catch(() => null);
            this.dirs.set(path, pending);
        }
        return pending;
    }

    public async file(path: string): Promise<Readable | null> {
        const cut = path.lastIndexOf('/');
        const dir = await this.dir(cut < 0 ? '' : path.slice(0, cut));
        try {
            return dir === null ? null : await (await dir.getFileHandle(path.slice(cut + 1))).getFile();
        } catch {
            return null;
        }
    }

    public async list(path: string): Promise<string[]> {
        const out: string[] = [];
        const walk = async (d: FileSystemDirectoryHandle, pre: string) => {
            for await (const [name, h] of (d as any).entries()) {
                if (h.kind === 'directory') await walk(h, `${pre}${name}/`);
                else out.push(pre + name);
            }
        };
        const d = await this.dir(path);
        try {
            if (d !== null) await walk(d, '');
        } catch {
            // A folder that went away or refused mid-walk: what was listed stands.
        }
        return out;
    }
}

// What a picked folder is kept for: VPKs, the BSPs in a maps folder, the games'
// signature files, and Momentum's loose content. A whole Steam `common` is 300k
// files (96 s for Chrome to list on the PC, 19 Oct) of which ~8,700 are these.
const KEEP = /\.vpk$|(^|\/)maps\/[^/]+\.bsp$|^[^/]+\.bsp$|(?:momentum\.fgd|gameinfo\.txt)$|(^|momentum\/)(materials|models)\/|(^|\/)scripts\/matcolours\.txt$/i;

class ListSource implements Source {
    private byPath = new Map<string, File>();

    constructor(files: FileList) {
        // webkitRelativePath starts with the picked folder's own name; drop it.
        for (let i = 0; i < files.length; i++) {
            const f = files[i];
            const rel = f.webkitRelativePath || f.name;
            const cut = rel.indexOf('/');
            const path = (cut > 0 ? rel.slice(cut + 1) : rel).toLowerCase();
            if (KEEP.test(path)) this.byPath.set(path, f);
        }
    }

    public async file(path: string): Promise<Readable | null> {
        return this.byPath.get(path.toLowerCase()) ?? null;
    }

    public async list(dir: string): Promise<string[]> {
        const pre = dir === '' ? '' : dir.toLowerCase() + '/';
        return [...this.byPath.keys()].filter((p) => p.startsWith(pre)).map((p) => p.slice(pre.length));
    }
}

// Each game from Steam's `common`, its own folder, or its gamedir, known by a
// file only it has. `rank` is mount priority, lowest first: the game's
// fs_addons order (cstrike before hl2), then Momentum's bundled HL2 copy last.
// Momentum keeps its own textures and models loose, not in VPKs.
const GAMES = [
    { name: 'Momentum Mod', dirs: ['Momentum Mod Playtest/momentum', 'momentum', ''], sig: 'momentum.fgd', vpks: [], loose: ['materials', 'models'], maps: true, rank: 0 },
    { name: 'Counter-Strike: Source', dirs: ['Counter-Strike Source/cstrike', 'cstrike', ''], sig: 'cstrike_pak_dir.vpk', vpks: ['cstrike_pak'], loose: [], maps: true, rank: 1 },
    { name: 'Half-Life 2', dirs: ['Half-Life 2/hl2', 'hl2', ''], sig: 'hl2_textures_dir.vpk', vpks: ['hl2_textures', 'hl2_misc', 'hl2_pak'], loose: [], maps: false, rank: 2 },
    { name: 'Momentum Mod (HL2 content)', dirs: ['Momentum Mod Playtest/mount', 'mount', ''], sig: 'hl2_dir.vpk', vpks: ['hl2', 'ep1', 'ep2'], loose: [], maps: false, rank: 3 },
    { name: 'Team Fortress 2', rank: 4, dirs: ['Team Fortress 2/tf', 'tf', ''], sig: 'tf2_misc_dir.vpk', vpks: ['tf2_misc', 'tf2_textures'], loose: [] },
    { name: 'Half-Life 2: Episode One', rank: 5, dirs: ['Half-Life 2/episodic', 'episodic', ''], sig: 'ep1_pak_dir.vpk', vpks: ['ep1_pak'], loose: [] },
    { name: 'Half-Life 2: Episode Two', rank: 6, dirs: ['Half-Life 2/ep2', 'ep2', ''], sig: 'ep2_pak_dir.vpk', vpks: ['ep2_pak'], loose: [] },
    { name: 'Portal', rank: 7, dirs: ['Portal/portal', 'portal', ''], sig: 'portal_pak_dir.vpk', vpks: ['portal_pak'], loose: [] },
    // pak01 isn't unique. Require the actual Source 1 directory and gameinfo.txt,
    // not game/csgo (Source 2) or another game's archive with the same name.
    { name: 'CS:GO Legacy (Source 1)', rank: 8, dirs: ['csgo legacy/csgo', 'Counter-Strike Global Offensive/csgo', 'csgo'],
        sig: 'gameinfo.txt', vpks: ['pak01'], loose: [] },
    { name: 'Portal 2', rank: 9, dirs: ['Portal 2/portal2', 'portal2'], sig: 'gameinfo.txt', vpks: ['pak01'], loose: [] },
];

export interface Mount {
    game: string;
    rank: number;
    vpks: string[];         // LOCAL path stems of VPK sets
    loose: { base: string; files: string[] } | null;   // LOCAL base and paths under it
    maps: string[];         // LOCAL directories of BSPs
    palette?: string;       // LOCAL WOS index, if present in the chosen folder
}

const MAPS_DIRS = ['ftesurf/maps', 'maps', 'ftesurf/downloads/maps', 'downloads/maps', 'qw/maps', 'qw/downloads/maps', ''];
const PALETTE_FILES = ['ftesurf/scripts/matcolours.txt', 'scripts/matcolours.txt'];

export function validMapName(name: string): boolean {
    return /^[a-z0-9][a-z0-9_.+-]{0,63}$/.test(name) && !name.includes('..');
}

export class GameFiles {
    private sources: (Source | null)[] = [];
    private bsp: File | null = null;
    public mounts: Mount[] = [];

    public addHandle(root: FileSystemDirectoryHandle): Promise<Mount[]> {
        return this.add(new HandleSource(root), root.name);
    }

    public addList(files: FileList): Promise<Mount[]> {
        return this.add(new ListSource(files), files[0]?.webkitRelativePath.split('/')[0]);
    }

    public addMapHandle(root: FileSystemDirectoryHandle, name: string): Promise<boolean> {
        return this.addMapFolder(new HandleSource(root), name);
    }

    public addMapList(files: FileList, name: string): Promise<boolean> {
        return this.addMapFolder(new ListSource(files), name);
    }

    public useMapFile(file: File, name: string): boolean {
        if (!validMapName(name) || file.name.toLowerCase() !== `${name}.bsp`) return false;
        this.bsp = file;
        return true;
    }

    private async addMapFolder(src: Source, name: string): Promise<boolean> {
        if (!validMapName(name)) return false;
        const dirs = (await Promise.all(MAPS_DIRS.map(async (dir) =>
            await src.file(dir ? `${dir}/${name}.bsp` : `${name}.bsp`) !== null ? dir : null)))
            .filter((dir) => dir !== null);
        if (dirs.length === 0) return false;
        this.bsp = null;
        const prefix = `${LOCAL}${this.sources.push(src) - 1}`;
        this.mounts.unshift({ game: 'World of Surf maps', rank: -1, vpks: [], loose: null,
            maps: dirs.map((dir) => dir ? `${prefix}/${dir}` : prefix) });
        const mount = this.mounts[0];
        for (const path of PALETTE_FILES) {
            if (await src.file(path) === null) continue;
            mount.palette = `${prefix}/${path}`;
            break;
        }
        return true;
    }

    public async add(src: Source, folder = ''): Promise<Mount[]> {
        const si = this.sources.push(null) - 1;
        const found: Mount[] = [];
        for (const g of GAMES) {
            const dirs = new Set(g.dirs);
            for (const d of g.dirs) {
                if (d.includes('/')) {
                    dirs.add(`steamapps/common/${d}`);
                    dirs.add(`common/${d}`);
                }
            }
            if (g.sig === 'gameinfo.txt' && dirs.has(folder.toLowerCase())) dirs.add('');
            for (const d of dirs) {
                const base = d ? d + '/' : '';
                if (await src.file(base + g.sig) === null)
                    continue;
                const vpks = [];
                for (const v of g.vpks)
                    if (await src.file(`${base}${v}_dir.vpk`) !== null)
                        vpks.push(`${LOCAL}${si}/${base}${v}`);
                if (g.sig === 'gameinfo.txt' && !vpks.length) continue;
                const loose: string[] = [];
                for (const l of g.loose)
                    for (const f of await src.list(base + l))
                        loose.push(`${l}/${f}`);
                found.push({ game: g.name, rank: g.rank, vpks, maps: g.maps ? [`${LOCAL}${si}/${base}maps`] : [],
                    loose: loose.length ? { base: `${LOCAL}${si}${d ? '/' + d : ''}`, files: loose } : null });
                break;
            }
        }
        if (found.length === 0) return found;
        this.sources[si] = src;
        this.mounts.push(...found);
        this.mounts.sort((a, b) => a.rank - b.rank);
        return found;
    }

    public async file(localPath: string): Promise<Readable | null> {
        const m = /^local:(\d+)(?:\/(.*))?$/.exec(localPath);
        if (m === null) return null;
        const src = this.sources[Number(m[1])];
        return src == null || m[2] === undefined ? null : src.file(m[2]);
    }

    public async findMap(name: string, explicitOnly: boolean): Promise<Readable | null> {
        if (!validMapName(name)) return null;
        if (this.bsp?.name.toLowerCase() === `${name}.bsp`) return this.bsp;
        for (const m of this.mounts) {
            if (explicitOnly && m.rank >= 0) continue;
            for (const dir of m.maps) {
                const f = await this.file(`${dir}/${name}.bsp`);
                if (f !== null) return f;
            }
        }
        return null;
    }
}

// noclip's fetcher, with `local:` paths answered from GameFiles.
export class Fetcher extends DataFetcher {
    constructor(public files: GameFiles) {
        super(null);
        this.useDevelopmentStorage = false;
    }

    // Each selected directory gets a unique local: prefix. Reuse just its
    // directory table across scenes, never a previous scene's file promises.
    private directories = new Map<string, ReturnType<typeof parseVPKDirectory>>();
    public async mountVPK(path: string): Promise<VPKMount> {
        let directory = this.directories.get(path);
        if (!directory) {
            directory = parseVPKDirectory(await this.fetchData(`${path}_dir.vpk`));
            this.directories.set(path, directory);
        }
        return new VPKMount(path, directory);
    }

    public override async fetchData(path: string, options: { rangeStart?: number | bigint; rangeSize?: number | bigint } = {}): Promise<NamedArrayBufferSlice> {
        if (!path.startsWith(LOCAL))
            return super.fetchData(path, options);
        const f = await this.files.file(path);
        if (f === null)
            throw new Error(`${path}: not found`);
        let part: { arrayBuffer(): Promise<ArrayBuffer> } = f;
        if (options.rangeStart !== undefined && options.rangeSize !== undefined) {
            const start = Number(options.rangeStart);
            part = f.slice(start, start + Number(options.rangeSize));
        }
        const slice = new ArrayBufferSlice(await part.arrayBuffer()) as NamedArrayBufferSlice;
        if (options.rangeSize !== undefined && slice.byteLength !== Number(options.rangeSize))
            throw new Error('Short read from selected archive');
        slice.name = path;
        return slice;
    }
}

// noclip's LooseMount asks Array.includes per lookup; a set, for a few thousand files.
class SetLooseMount extends LooseMount {
    private set: Set<string>;
    constructor(path: string, files: string[]) {
        super(path, files);
        this.set = new Set(files.map((f) => f.toLowerCase()));
    }
    public override hasEntry(resolvedPath: string): boolean { return this.set.has(resolvedPath); }
}

// A map's own pakfile wins over mounted games, as in the game since Patch 765
// and in Source itself; noclip searches its VPKs first. Then the games, then what
// an earlier visit kept from them (`kept`), and what nothing provides is stood
// in for (missing.ts) and counted, so the page can say what it lacks.
export class MapFileSystem extends SourceFileSystem {
    public missing = new Set<string>();
    public fromKept = 0;
    public palette = new Map<string, Colour>();
    public index: ContentIndex | null = null;
    public readonly indexed = new Set<string>();
    public readonly failures = new Set<string>();
    public preview = false;
    private packed = new Map<string, ZipFileEntry>();
    private sliceStart = performance.now();
    private pause: Promise<void> | null = null;

    public override addPakFile(pak: ZipFile): void {
        // First match wins, without rescanning the ZIP on every lookup.
        for (const entry of pak) {
            const path = entry.filename.toLowerCase().replace(/\\/g, '/');
            if (!this.packed.has(path)) this.packed.set(path, entry);
        }
    }

    constructor(fetcher: DataFetcher, private kept: Store, private keepNew: boolean,
            private colours: ReadonlyMap<string, Colour> = new Map()) {
        super(fetcher);
    }

    public addLoose(base: string, files: string[]): void {
        this.loose.push(new SetLooseMount(base, files));
    }

    private realFile(path: string): boolean {
        return this.packed.has(path) || (!this.preview && (super.hasEntry(path) || this.kept.has(path)));
    }

    // Only VMT.ts's last retry gets a stand-in. Models stop at the first
    // matching cdmaterials folder, so normal existence tests must stay exact.
    public override hasEntry(resolvedPath: string): boolean {
        return this.realFile(resolvedPath) ||
            (resolvedPath.startsWith('materials/materials/') && resolvedPath.endsWith('.vmt'));
    }

    public override async fetchFileData(resolvedPath: string): Promise<ArrayBufferSlice | null> {
        const bytes = await this.fetchRaw(resolvedPath);
        return bytes && resolvedPath.endsWith('.vtf') ? decodeStrata(bytes) : bytes;
    }

    private async fetchRaw(resolvedPath: string): Promise<ArrayBufferSlice | null> {
        // Some maps use a game-qualified path or a missing map-specific
        // cubemap patch. Never override an actual file at that exact path.
        if (resolvedPath.startsWith('materials/materials/') && !this.realFile(resolvedPath))
            resolvedPath = resolvedPath.slice('materials/'.length);
        if (resolvedPath.startsWith('materials/_hl2/') && !this.realFile(resolvedPath))
            resolvedPath = resolvedPath.replace('materials/_hl2/', 'materials/');
        if (resolvedPath.startsWith('materials/maps/') && resolvedPath.endsWith('.vmt') && !this.realFile(resolvedPath)) {
            const base = resolvedPath.replace(/^materials\/maps\/[^/]+\//, 'materials/').replace(/(_-?\d+){3}\.vmt$/, '.vmt');
            if (this.realFile(base)) resolvedPath = base;
        }
        const entry = this.packed.get(resolvedPath);
        if (entry) {
            // Leave paint opportunities between batches of synchronous LZMA
            // inflates. All waiting reads share the same yield, not N timers.
            while (this.pause || performance.now() - this.sliceStart >= 10) {
                this.pause ??= new Promise<void>(resolve => setTimeout(() => {
                    this.sliceStart = performance.now();
                    this.pause = null;
                    resolve();
                }, 0));
                await this.pause;
            }
            return decompressZipFileEntry(entry);
        }
        if (resolvedPath.startsWith(MISSING_DIR)) return this.standIn(resolvedPath);
        // Past the pakfile, anything super finds is the visitor's own game files.
        let found = null, unreadable = false;
        if (!this.preview) {
            try { found = await super.fetchFileData(resolvedPath); }
            catch { unreadable = true; } // a directory without its corresponding archive part
        }
        if (found !== null) {
            if (this.keepNew && !this.kept.has(resolvedPath))
                void this.kept.put(resolvedPath, found.copyToBuffer());
            return found;
        }
        const stored = this.preview ? null : await this.kept.get(resolvedPath);
        if (stored !== null) {
            this.fromKept++;
            return new ArrayBufferSlice(stored);
        }
        const path = resolvedPath;
        if (/\.(vmt|vtf|mdl)$/.test(path) || unreadable) this.missing.add(path + (unreadable ? ' (unreadable)' : ''));
        if (path.endsWith('.vmt')) {
            const name = path.slice('materials/'.length, -4);
            return missingMaterial(path, this.index?.colours[name]?.[6] === 't');
        }
        if (path.endsWith('.vtf')) return this.standIn(path);
        return null;
    }

    private standIn(path: string): ArrayBufferSlice {
        const name = path.slice(path.startsWith(MISSING_DIR) ? MISSING_DIR.length : 'materials/'.length, -4);
        const entry = this.index?.colours[name];
        const rgb = this.palette.get(name) ?? indexColour(entry, path.startsWith(MISSING_DIR));
        if (rgb) this.indexed.add(name);
        const tile = this.index?.patterns[patternName(name)];
        return missingTexture(name, rgb ?? this.colours.get(name), tile, entry?.[6] === 't');
    }
}
